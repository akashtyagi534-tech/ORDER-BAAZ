import os
import json
import time
import math
import secrets
from datetime import datetime, timedelta
from typing import Optional
from collections import deque

import httpx
from fastapi import FastAPI, Depends, HTTPException, Header
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse
from pydantic import BaseModel
from sqlalchemy import create_engine, Column, Integer, String, Boolean, Float, Text, DateTime, text
from sqlalchemy.orm import declarative_base, sessionmaker, Session

DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./orderbaaz.db")
if DATABASE_URL.startswith("postgres://"):
    DATABASE_URL = DATABASE_URL.replace("postgres://", "postgresql://", 1)

ADMIN_SECRET = os.getenv("ADMIN_SECRET", "OrderBaaz@2026")

connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, connect_args=connect_args, pool_pre_ping=True)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

RECENT_ERRORS = deque(maxlen=30)
LIVE_HOTSPOTS = deque(maxlen=200)


class AppConfig(Base):
    __tablename__ = "app_config"
    id = Column(Integer, primary_key=True, index=True)
    google_maps_api_key = Column(String(255), default="")
    upi_id = Column(String(120), default="orderbaaz@upi")
    upi_name = Column(String(120), default="OrderBaaz Pro")
    upi_qr_url = Column(Text, default="")
    support_whatsapp = Column(String(30), default="919999999999")
    plans_json = Column(Text, default='[{"id":"plan_7","name":"Starter 7 Days","days":7,"price":149,"tier":"Normal","visible":true,"badge":"Starter"},{"id":"plan_15","name":"Pro 15 Days","days":15,"price":299,"tier":"Normal","visible":true,"badge":"Popular"},{"id":"plan_30","name":"VIP 30 Days","days":30,"price":499,"tier":"VIP","visible":true,"badge":"VIP Turbo"}]')
    maintenance_mode = Column(Boolean, default=False)
    maintenance_message = Column(Text, default="Server upgrade in progress. Please check back shortly.")
    maintenance_image_b64 = Column(Text, default="")
    latest_app_version = Column(String(40), default="4.0.8")
    force_update = Column(Boolean, default=False)
    require_selfie = Column(Boolean, default=False)
    device_reset_v24 = Column(Boolean, default=False)
    broadcast_message = Column(Text, default="OrderBaaz Pro v4.0 Turbo: Notification Wake-Jump + Multi-Store Auto-Rotation + 0.1s Voice Auto-Picker Active!")


class RiderUser(Base):
    __tablename__ = "rider_users"
    id = Column(Integer, primary_key=True, index=True)
    name = Column(String(120), nullable=False)
    phone = Column(String(20), unique=True, index=True, nullable=False)
    password = Column(String(120), nullable=False)
    city = Column(String(80), default="Jabalpur")
    device_id = Column(String(160), default="")
    is_blocked = Column(Boolean, default=False)
    orders_picked = Column(Integer, default=0)
    plan_tier = Column(String(20), default="Normal")
    photo_base64 = Column(Text, default="")
    sub_expires_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.utcnow)


class PaymentRequest(Base):
    __tablename__ = "payment_requests"
    id = Column(Integer, primary_key=True, index=True)
    rider_id = Column(Integer, index=True)
    rider_name = Column(String(120))
    rider_phone = Column(String(20))
    plan_name = Column(String(80))
    days = Column(Integer, default=30)
    amount = Column(Float, default=0.0)
    utr_number = Column(String(100), nullable=False)
    status = Column(String(30), default="pending")
    created_at = Column(DateTime, default=datetime.utcnow)


class ActivationKey(Base):
    __tablename__ = "activation_keys"
    id = Column(Integer, primary_key=True, index=True)
    code = Column(String(40), unique=True, index=True, nullable=False)
    days = Column(Integer, default=30)
    is_used = Column(Boolean, default=False)
    used_by_phone = Column(String(20), default="")
    created_at = Column(DateTime, default=datetime.utcnow)
    used_at = Column(DateTime, nullable=True)


Base.metadata.create_all(bind=engine)


def run_safe_migrations():
    statements = [
        "ALTER TABLE rider_users ADD COLUMN device_id VARCHAR(160) DEFAULT ''",
        "ALTER TABLE rider_users ADD COLUMN orders_picked INTEGER DEFAULT 0",
        "ALTER TABLE rider_users ADD COLUMN plan_tier VARCHAR(20) DEFAULT 'Normal'",
        "ALTER TABLE rider_users ADD COLUMN photo_base64 TEXT DEFAULT ''",
        "ALTER TABLE app_config ADD COLUMN maintenance_message TEXT DEFAULT 'Server upgrade in progress.'",
        "ALTER TABLE app_config ADD COLUMN latest_app_version VARCHAR(40) DEFAULT '4.0.8'",
        "ALTER TABLE app_config ADD COLUMN force_update BOOLEAN DEFAULT FALSE",
        "ALTER TABLE app_config ADD COLUMN require_selfie BOOLEAN DEFAULT FALSE",
        "ALTER TABLE app_config ADD COLUMN upi_name VARCHAR(120) DEFAULT 'OrderBaaz Pro'",
        "ALTER TABLE app_config ADD COLUMN device_reset_v24 BOOLEAN DEFAULT FALSE",
    ]
    with engine.begin() as conn:
        for stmt in statements:
            try:
                conn.execute(text(stmt))
            except Exception:
                pass


run_safe_migrations()


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def get_or_create_config(db: Session) -> AppConfig:
    cfg = db.query(AppConfig).first()
    if not cfg:
        cfg = AppConfig()
        db.add(cfg)
        db.commit()
        db.refresh(cfg)
    if not getattr(cfg, "device_reset_v24", False):
        db.query(RiderUser).update({RiderUser.device_id: ""})
        cfg.device_reset_v24 = True
        db.commit()
        db.refresh(cfg)
    return cfg


def log_err(component: str, detail: str):
    RECENT_ERRORS.appendleft({
        "time": datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S UTC"),
        "component": component,
        "error": detail[:300]
    })


app = FastAPI(title="OrderBaaz Pro v4.0 Turbo Dispatch API", version="4.0.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


class AuthReq(BaseModel):
    name: Optional[str] = "Rider"
    phone: str
    password: str
    city: Optional[str] = "Jabalpur"
    device_id: Optional[str] = ""


class PaymentSubmitReq(BaseModel):
    rider_id: Optional[int] = None
    phone: Optional[str] = ""
    mobile: Optional[str] = ""
    plan_id: str
    utr_number: str


class HotspotPingReq(BaseModel):
    platform: str
    store_name: str
    lat: float
    lng: float
    payout: float = 0.0
    phone: Optional[str] = ""


class AdminLoginReq(BaseModel):
    secret: str


class AdminConfigUpdate(BaseModel):
    google_maps_api_key: Optional[str] = None
    upi_id: Optional[str] = None
    upi_name: Optional[str] = None
    upi_qr_url: Optional[str] = None
    support_whatsapp: Optional[str] = None
    plans_json: Optional[str] = None
    maintenance_mode: Optional[bool] = None
    maintenance_message: Optional[str] = None
    maintenance_image_b64: Optional[str] = None
    latest_app_version: Optional[str] = None
    force_update: Optional[bool] = None
    require_selfie: Optional[bool] = None
    broadcast_message: Optional[str] = None


class PaymentConfigReq(BaseModel):
    upi_id: str
    upi_name: Optional[str] = "OrderBaaz Pro"
    upi_qr_url: Optional[str] = ""


class AdminAddRiderReq(BaseModel):
    name: str
    mobile: Optional[str] = ""
    phone: Optional[str] = ""
    password: Optional[str] = "1234"
    days: int = 30
    plan_tier: Optional[str] = "Normal"
    city: Optional[str] = "Jabalpur"


class GenerateKeyReq(BaseModel):
    days: int = 30


class RedeemKeyReq(BaseModel):
    rider_id: Optional[int] = None
    phone: Optional[str] = ""
    mobile: Optional[str] = ""
    name: Optional[str] = "Rider"
    code: Optional[str] = ""
    key_code: Optional[str] = ""
    device_id: Optional[str] = ""


class RiderStatusReq(BaseModel):
    rider_id: Optional[int] = None
    phone: Optional[str] = ""
    mobile: Optional[str] = ""
    device_id: Optional[str] = ""


class RiderActionReq(BaseModel):
    rider_id: Optional[int] = None
    mobile: Optional[str] = None
    phone: Optional[str] = None
    action: str
    days: int = 30
    plan_tier: Optional[str] = None


class UploadPhotoReq(BaseModel):
    phone: str
    photo_base64: str


class PlansUpdateReq(BaseModel):
    plans: list


def normalize_phone(raw: str) -> str:
    digits = "".join(ch for ch in (raw or "") if ch.isdigit())
    if len(digits) > 10 and digits.startswith("91"):
        digits = digits[-10:]
    return digits


@app.get("/health")
def health():
    return {"status": "ok", "service": "OrderBaaz Pro v4.0 Turbo", "timestamp": datetime.utcnow().isoformat()}


@app.get("/api/config")
@app.get("/api/app/config")
def public_config(db: Session = Depends(get_db)):
    cfg = get_or_create_config(db)
    try:
        plans = json.loads(cfg.plans_json or "[]")
    except Exception:
        plans = []
    return {
        "maintenance_mode": cfg.maintenance_mode,
        "maintenance_message": cfg.maintenance_message,
        "maintenance_image_b64": cfg.maintenance_image_b64,
        "latest_app_version": cfg.latest_app_version,
        "force_update": cfg.force_update,
        "require_selfie": cfg.require_selfie,
        "upi_id": cfg.upi_id,
        "upi_name": cfg.upi_name or "OrderBaaz Pro",
        "upi_qr_url": cfg.upi_qr_url,
        "support_whatsapp": cfg.support_whatsapp,
        "plans": plans,
        "broadcast_message": cfg.broadcast_message,
        "has_google_key": bool((cfg.google_maps_api_key or "").strip()),
    }


def verify_admin(x_admin_secret: str = Header(default="")):
    if x_admin_secret != ADMIN_SECRET:
        raise HTTPException(status_code=401, detail="Invalid Admin Secret")


@app.get("/api/plans")
def get_public_plans(db: Session = Depends(get_db)):
    cfg = get_or_create_config(db)
    try:
        plans = json.loads(cfg.plans_json or "[]")
    except Exception:
        plans = []
    visible_plans = [p for p in plans if p.get("visible", True)]
    return {
        "plans": visible_plans,
        "upi_id": cfg.upi_id,
        "upi_name": cfg.upi_name or "OrderBaaz Pro",
        "upi_qr_url": cfg.upi_qr_url,
        "support_whatsapp": cfg.support_whatsapp,
    }


@app.post("/api/admin/plans")
def update_admin_plans(payload: PlansUpdateReq, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    cfg = get_or_create_config(db)
    cfg.plans_json = json.dumps(payload.plans)
    db.commit()
    return {"status": "saved", "plans": payload.plans}


@app.post("/api/rider/upload-photo")
def upload_rider_photo(payload: UploadPhotoReq, db: Session = Depends(get_db)):
    phone = normalize_phone(payload.phone)
    user = db.query(RiderUser).filter(RiderUser.phone == phone).first()
    if not user:
        raise HTTPException(status_code=404, detail="Rider not found")
    user.photo_base64 = payload.photo_base64.strip()
    db.commit()
    return {"status": "uploaded"}


def _expiry_meta(sub_expires_at: Optional[datetime], now: datetime) -> tuple[str, int, int]:
    if not sub_expires_at:
        return "", 0, 0
    iso = sub_expires_at.strftime("%Y-%m-%dT%H:%M:%SZ")
    rem = max(0, int((sub_expires_at - now).total_seconds()))
    days_left = max(0, (sub_expires_at - now).days) if rem > 0 else 0
    return iso, rem, days_left


def _build_auth_response(user: RiderUser) -> dict:
    now = datetime.utcnow()
    exp_iso, rem_sec, days_left = _expiry_meta(user.sub_expires_at, now)
    is_active = (not user.is_blocked) and (rem_sec > 0)
    return {
        "rider_id": user.id,
        "name": user.name,
        "phone": user.phone,
        "city": user.city,
        "is_blocked": user.is_blocked,
        "subscription_active": is_active,
        "days_left": days_left if is_active else 0,
        "subscription_expires_at": exp_iso,
        "remaining_seconds": rem_sec if not user.is_blocked else 0,
        "orders_picked": user.orders_picked or 0,
        "plan_tier": user.plan_tier or "Normal",
        "photo_base64": user.photo_base64 or "",
    }


@app.post("/api/auth/login-or-register")
@app.post("/api/login")
@app.post("/api/register")
def login_or_register(payload: AuthReq, db: Session = Depends(get_db)):
    phone = normalize_phone(payload.phone)
    password = (payload.password or "").strip()
    dev_id = (payload.device_id or "").strip()
    if len(phone) < 10:
        raise HTTPException(status_code=400, detail="Valid 10-digit mobile number required")
    if not password:
        raise HTTPException(status_code=400, detail="Password is required")
    user = db.query(RiderUser).filter(RiderUser.phone == phone).first()
    if not user:
        user = RiderUser(
            name=(payload.name or "").strip() or "Rider",
            phone=phone,
            password=password,
            city=(payload.city or "").strip() or "Jabalpur",
            device_id=dev_id,
            sub_expires_at=datetime.utcnow() + timedelta(days=1),
        )
        db.add(user)
        db.commit()
        db.refresh(user)
    else:
        if user.is_blocked:
            raise HTTPException(status_code=403, detail="Your account is suspended by Admin.")
        if user.password != password:
            raise HTTPException(status_code=401, detail="Wrong password for this mobile number")
        if user.device_id and dev_id and user.device_id != dev_id:
            raise HTTPException(status_code=403, detail="Account locked to another phone! Ask Admin to Reset Device Lock.")
        if not user.device_id and dev_id:
            user.device_id = dev_id
            db.commit()

    return _build_auth_response(user)


@app.post("/api/admin/login")
def admin_login(payload: AdminLoginReq):
    if payload.secret.strip() != ADMIN_SECRET:
        raise HTTPException(status_code=401, detail="Invalid Admin Secret")
    return {"status": "ok", "role": "admin"}


def _find_rider(db: Session, rider_id: Optional[int] = None, phone_raw: str = "") -> Optional[RiderUser]:
    if rider_id:
        u = db.query(RiderUser).filter(RiderUser.id == rider_id).first()
        if u:
            return u
    norm = normalize_phone(phone_raw)
    if norm:
        u = db.query(RiderUser).filter(RiderUser.phone == norm).first()
        if u:
            return u
    return None


def _build_rider_status_response(cfg: AppConfig, user: RiderUser, device_id: str) -> dict:
    device_mismatch = bool(user.device_id and device_id and user.device_id != device_id)
    now = datetime.utcnow()
    exp_iso, rem_sec, days_left = _expiry_meta(user.sub_expires_at, now)
    is_active = (not user.is_blocked) and (not device_mismatch) and (rem_sec > 0)
    return {
        "rider_id": user.id,
        "name": user.name,
        "phone": user.phone,
        "subscription_active": is_active,
        "is_blocked": user.is_blocked,
        "device_mismatch": device_mismatch,
        "days_left": days_left if is_active else 0,
        "subscription_expires_at": exp_iso,
        "remaining_seconds": rem_sec if (not user.is_blocked and not device_mismatch) else 0,
        "plan_tier": user.plan_tier or "Normal",
        "photo_base64": user.photo_base64 or "",
        "maintenance_mode": cfg.maintenance_mode,
        "maintenance_message": cfg.maintenance_message,
        "maintenance_image_b64": cfg.maintenance_image_b64,
        "broadcast_message": cfg.broadcast_message,
    }


@app.get("/api/rider/status/{phone}")
def rider_status(phone: str, device_id: str = "", db: Session = Depends(get_db)):
    cfg = get_or_create_config(db)
    user = _find_rider(db, phone_raw=phone)
    if not user:
        raise HTTPException(status_code=404, detail="Rider account not found")
    return _build_rider_status_response(cfg, user, device_id)


@app.post("/api/rider/status")
def rider_status_post(payload: RiderStatusReq, db: Session = Depends(get_db)):
    cfg = get_or_create_config(db)
    user = _find_rider(db, rider_id=payload.rider_id, phone_raw=(payload.mobile or payload.phone or ""))
    if not user:
        raise HTTPException(status_code=404, detail="Rider account not found")
    return _build_rider_status_response(cfg, user, (payload.device_id or "").strip())


@app.post("/api/payment/submit")
@app.post("/api/rider/submit-payment")
def submit_payment(payload: PaymentSubmitReq, db: Session = Depends(get_db)):
    cfg = get_or_create_config(db)
    user = _find_rider(db, payload.rider_id, payload.phone or payload.mobile or "")
    if not user:
        raise HTTPException(status_code=404, detail="Rider account not found")
    plans = json.loads(cfg.plans_json or "[]")
    selected = next((p for p in plans if p["id"] == payload.plan_id), None)
    if not selected:
        raise HTTPException(status_code=400, detail="Invalid plan selected")
    pr = PaymentRequest(
        rider_id=user.id,
        rider_name=user.name,
        rider_phone=user.phone,
        plan_name=selected["name"],
        days=int(selected["days"]),
        amount=float(selected["price"]),
        utr_number=payload.utr_number.strip(),
        status="pending",
    )
    db.add(pr)
    db.commit()
    return {"status": "submitted", "payment_id": pr.id}


@app.post("/api/radar/ping-order")
def ping_hotspot(payload: HotspotPingReq, db: Session = Depends(get_db)):
    LIVE_HOTSPOTS.appendleft({
        "platform": payload.platform,
        "store_name": payload.store_name,
        "lat": payload.lat,
        "lng": payload.lng,
        "payout": payload.payout,
        "ts": time.time(),
    })
    phone = normalize_phone(payload.phone or "")
    if phone:
        user = db.query(RiderUser).filter(RiderUser.phone == phone).first()
        if user:
            user.orders_picked = (user.orders_picked or 0) + 1
            db.commit()
    return {"status": "recorded"}


@app.get("/api/dispatch/nearby-stores")
async def nearby_stores(lat: float, lng: float, platform: str = "all", db: Session = Depends(get_db)):
    cfg = get_or_create_config(db)
    api_key = (cfg.google_maps_api_key or "").strip()

    ist_hour = (datetime.utcnow() + timedelta(hours=5, minutes=30)).hour
    if 7 <= ist_hour < 11:
        peak_tip = "MORNING GROCERY PEAK (7-11 AM): Blinkit, BigBasket, Instamart & Zepto firing fast!"
    elif 12 <= ist_hour < 16:
        peak_tip = "LUNCH RUSH PEAK (12-4 PM): Zomato & Swiggy Restaurant Clusters at max demand!"
    elif 16 <= ist_hour < 19:
        peak_tip = "EVENING SNACKS & QUICK-COMMERCE (4-7 PM): Blinkit, Zepto & Cafe hubs active!"
    else:
        peak_tip = "DINNER & LATE-NIGHT SURGE (7 PM+): Zomato, Swiggy & Instamart high-payout surge!"

    def build_priority_pin(store_lat: float, store_lng: float, idx: int):
        angle = (idx * 1.1) % (2 * math.pi)
        offset_lat = (12.0 / 111320.0) * math.cos(angle)
        offset_lng = (12.0 / (111320.0 * max(0.2, math.cos(math.radians(store_lat))))) * math.sin(angle)
        return round(store_lat + offset_lat, 6), round(store_lng + offset_lng, 6)

    cutoff = time.time() - 1200
    recent_pings = [h for h in LIVE_HOTSPOTS if h["ts"] >= cutoff]

    stores = []
    if api_key:
        query_map = {
            "ola": "railway station airport metro hub market",
            "uber": "airport business park railway station mall",
            "rapido": "metro station college market bus stand",
            "shadowfax": "courier hub dark store market",
            "porter": "transport market wholesale industrial hub",
            "blinkit": "Blinkit store",
            "zepto": "Zepto dark store",
            "instamart": "Swiggy Instamart store",
            "bigbasket": "BigBasket hub store",
            "zomato": "popular restaurant",
            "swiggy": "restaurant delivery hub",
            "all": "metro station railway hub Blinkit Zepto restaurant market",
        }
        q = query_map.get(platform.lower(), query_map["all"])
        url = "https://maps.googleapis.com/maps/api/place/textsearch/json"
        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                r = await client.get(url, params={"query": q, "location": f"{lat},{lng}", "radius": 3000, "key": api_key})
                data = r.json()
                if data.get("status") not in ("OK", "ZERO_RESULTS"):
                    log_err("GOOGLE_MAPS_API_KEY", f"{data.get('status')}: {data.get('error_message', 'Key error')}")
                for i, item in enumerate(data.get("results", [])[:8]):
                    loc = item["geometry"]["location"]
                    p_lat, p_lng = build_priority_pin(loc["lat"], loc["lng"], i)
                    dist_m = int(math.hypot((loc["lat"] - lat) * 111320, (loc["lng"] - lng) * 111320 * math.cos(math.radians(lat))))
                    if dist_m > 3000:
                        continue
                    hot_hits = sum(1 for h in recent_pings if math.hypot((h["lat"] - loc["lat"]) * 111320, (h["lng"] - loc["lng"]) * 111320) < 3000)
                    stores.append({
                        "name": item.get("name"),
                        "address": item.get("formatted_address", "Nearby 3km Zone"),
                        "store_lat": loc["lat"],
                        "store_lng": loc["lng"],
                        "priority_pin_lat": p_lat,
                        "priority_pin_lng": p_lng,
                        "distance_m": dist_m,
                        "eta_min": max(1, round(dist_m / 350)),
                        "traffic": "CLEAR",
                        "is_hotspot": hot_hits > 0 or i == 0,
                        "surge_bonus": "+₹25 SURGE" if (hot_hits >= 2 or i == 0) else "HIGH DEMAND",
                        "live_orders_20m": hot_hits + (4 if i == 0 else 1),
                        "priority_score": max(90, 99 - i * 2),
                    })
        except Exception as e:
            log_err("GOOGLE_MAPS_API_KEY", str(e))

    if not stores:
        presets = [
            ("Ola / Uber Peak Cab & Auto Zone (1.2km)", 0.0085, 0.0062, 8, "+₹30 SURGE"),
            ("Rapido Metro & Transit Feeder Hub (1.6km)", -0.0110, 0.0085, 6, "+₹20 SURGE"),
            ("Blinkit / Zepto 3-km Quick Hub (0.9km)", 0.0055, -0.0060, 7, "+₹20 SURGE"),
            ("Zomato / Swiggy / Shadowfax Cluster (1.9km)", -0.0135, -0.0095, 5, "HIGH DEMAND"),
            ("Porter Commercial Load Hub (2.4km)", 0.0165, -0.0125, 4, "ACTIVE"),
        ]
        for i, (label, dlat, dlng, hits, surge) in enumerate(presets):
            s_lat, s_lng = round(lat + dlat, 6), round(lng + dlng, 6)
            p_lat, p_lng = build_priority_pin(s_lat, s_lng, i)
            dist_m = int(math.hypot(dlat * 111320, dlng * 111320))
            stores.append({
                "name": label,
                "address": "Zero-ETA Clear Polygon Zone",
                "store_lat": s_lat,
                "store_lng": s_lng,
                "priority_pin_lat": p_lat,
                "priority_pin_lng": p_lng,
                "distance_m": dist_m,
                "eta_min": 1,
                "traffic": "CLEAR",
                "is_hotspot": True,
                "surge_bonus": surge,
                "live_orders_20m": hits,
                "priority_score": 99 - i * 2,
            })

    return {"stores": stores, "peak_tip": peak_tip}


@app.get("/api/admin/overview")
@app.get("/api/admin/riders")
def admin_overview(db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    cfg = get_or_create_config(db)
    riders = db.query(RiderUser).order_by(RiderUser.id.desc()).all()
    payments = db.query(PaymentRequest).order_by(PaymentRequest.id.desc()).limit(40).all()
    now = datetime.utcnow()
    rider_rows = []
    active_count = 0
    total_orders = 0
    for r in riders:
        exp_iso, rem_sec, days_left = _expiry_meta(r.sub_expires_at, now)
        is_active = (not r.is_blocked) and (rem_sec > 0)
        if is_active:
            active_count += 1
        orders = r.orders_picked or 0
        total_orders += orders
        if r.is_blocked:
            plan_status = "Blocked"
        elif is_active and days_left <= 1:
            plan_status = "Trial"
        elif is_active:
            plan_status = "Active"
        else:
            plan_status = "Expired"
        rider_rows.append({
            "id": r.id,
            "name": r.name,
            "phone": r.phone,
            "city": r.city,
            "device_id": r.device_id or "",
            "is_blocked": r.is_blocked,
            "active": is_active,
            "plan_status": plan_status,
            "plan_tier": r.plan_tier or "Normal",
            "photo_base64": r.photo_base64 or "",
            "days_left": days_left if is_active else 0,
            "subscription_expires_at": exp_iso,
            "remaining_seconds": rem_sec if not r.is_blocked else 0,
            "expires_at": r.sub_expires_at.strftime("%Y-%m-%d %H:%M") if r.sub_expires_at else "N/A",
            "orders_picked": orders,
        })
    return {
        "stats": {
            "total_riders": len(riders),
            "active_subscriptions": active_count,
            "expired_or_pending": len(riders) - active_count,
            "total_orders_picked": total_orders,
        },
        "config": {
            "google_maps_api_key": cfg.google_maps_api_key,
            "upi_id": cfg.upi_id,
            "upi_name": cfg.upi_name or "OrderBaaz Pro",
            "upi_qr_url": cfg.upi_qr_url,
            "support_whatsapp": cfg.support_whatsapp,
            "plans_json": cfg.plans_json,
            "maintenance_mode": cfg.maintenance_mode,
            "maintenance_message": cfg.maintenance_message,
            "maintenance_image_b64": cfg.maintenance_image_b64,
            "latest_app_version": cfg.latest_app_version,
            "force_update": cfg.force_update,
            "require_selfie": cfg.require_selfie,
            "broadcast_message": cfg.broadcast_message,
        },
        "riders": rider_rows,
        "payments": [
            {
                "id": p.id,
                "rider_id": p.rider_id,
                "rider_name": p.rider_name,
                "rider_phone": p.rider_phone,
                "plan_name": p.plan_name,
                "days": p.days,
                "amount": p.amount,
                "utr_number": p.utr_number,
                "status": p.status,
            }
            for p in payments
        ],
    }


@app.get("/api/admin/system-health")
async def admin_system_health(db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    cfg = get_or_create_config(db)
    checks = []
    t0 = time.perf_counter()
    try:
        db.execute(AppConfig.__table__.select().limit(1))
        dialect = engine.dialect.name
        db_label = "DATABASE_URL (Railway PostgreSQL)" if "postgres" in dialect else "DATABASE_URL (SQLite Fallback)"
        checks.append({
            "key": db_label,
            "status": "working" if "postgres" in dialect else "warning",
            "latency_ms": int((time.perf_counter() - t0) * 1000),
            "detail": "Connected & schema healthy" if "postgres" in dialect else "Using local SQLite (attach PostgreSQL DATABASE_URL for persistence)"
        })
    except Exception as e:
        checks.append({"key": "DATABASE_URL", "status": "error", "latency_ms": 0, "detail": str(e)})

    gkey = (cfg.google_maps_api_key or "").strip()
    if not gkey:
        checks.append({
            "key": "GOOGLE_MAPS_API_KEY",
            "status": "warning",
            "latency_ms": 0,
            "detail": "Not configured yet (using smart fallback hotspots)"
        })
    else:
        t1 = time.perf_counter()
        try:
            async with httpx.AsyncClient(timeout=6.0) as client:
                r = await client.get(
                    "https://maps.googleapis.com/maps/api/place/textsearch/json",
                    params={"query": "supermarket", "location": "23.1815,79.9864", "radius": 1000, "key": gkey},
                )
                d = r.json()
                lat_ms = int((time.perf_counter() - t1) * 1000)
                if d.get("status") in ("OK", "ZERO_RESULTS"):
                    checks.append({"key": "GOOGLE_MAPS_API_KEY", "status": "working", "latency_ms": lat_ms, "detail": "Live Places & ETA API Active"})
                else:
                    msg = f"{d.get('status')}: {d.get('error_message', 'Invalid API Key')}"
                    log_err("GOOGLE_MAPS_API_KEY", msg)
                    checks.append({"key": "GOOGLE_MAPS_API_KEY", "status": "error", "latency_ms": lat_ms, "detail": msg})
        except Exception as e:
            log_err("GOOGLE_MAPS_API_KEY", str(e))
            checks.append({"key": "GOOGLE_MAPS_API_KEY", "status": "error", "latency_ms": 0, "detail": str(e)})

    return {"checks": checks, "recent_errors": list(RECENT_ERRORS)}


@app.post("/api/admin/config")
@app.post("/api/admin/settings")
def update_admin_config(payload: AdminConfigUpdate, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    cfg = get_or_create_config(db)
    for field, val in payload.model_dump(exclude_none=True).items():
        setattr(cfg, field, val)
    db.commit()
    return {"status": "saved"}


@app.post("/api/admin/reset-all-devices")
def admin_reset_all_devices(db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    count = db.query(RiderUser).update({RiderUser.device_id: ""})
    db.commit()
    return {"status": "reset_all", "count": count}


@app.post("/api/admin/rider-action")
@app.post("/api/admin/subscription")
def admin_rider_action(payload: RiderActionReq, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    user = _find_rider(db, rider_id=payload.rider_id, phone_raw=(payload.mobile or payload.phone or ""))
    if not user:
        raise HTTPException(status_code=404, detail="Rider not found")
    now = datetime.utcnow()
    if payload.action == "activate":
        base = user.sub_expires_at if (user.sub_expires_at and user.sub_expires_at > now) else now
        user.sub_expires_at = base + timedelta(days=payload.days)
        user.is_blocked = False
        if payload.plan_tier in ("Normal", "VIP"):
            user.plan_tier = payload.plan_tier
    elif payload.action == "set_tier":
        user.plan_tier = "VIP" if payload.plan_tier == "VIP" else "Normal"
    elif payload.action == "block":
        user.is_blocked = True
    elif payload.action == "unblock":
        user.is_blocked = False
    elif payload.action == "reset_device":
        user.device_id = ""
    elif payload.action == "delete":
        db.delete(user)
        db.commit()
        return {"status": "deleted"}
    db.commit()
    exp_iso, rem_sec, days_left = _expiry_meta(user.sub_expires_at, now)
    return {
        "status": "updated",
        "rider_id": user.id,
        "days_left": days_left,
        "subscription_expires_at": exp_iso,
        "remaining_seconds": rem_sec,
    }


@app.delete("/api/admin/rider/{rider_id}")
def delete_rider(rider_id: int, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    user = db.query(RiderUser).filter(RiderUser.id == rider_id).first()
    if not user:
        raise HTTPException(status_code=404, detail="Rider not found")
    db.delete(user)
    db.commit()
    return {"status": "deleted"}


@app.post("/api/admin/generate-key")
def generate_activation_key(payload: GenerateKeyReq, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    days = max(1, min(365, payload.days))
    code = f"OB-{days}D-{secrets.token_hex(3).upper()}"
    ak = ActivationKey(code=code, days=days)
    db.add(ak)
    db.commit()
    db.refresh(ak)
    return {"id": ak.id, "code": ak.code, "days": ak.days, "is_used": ak.is_used}


@app.get("/api/admin/keys")
def list_activation_keys(db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    keys = db.query(ActivationKey).order_by(ActivationKey.id.desc()).limit(30).all()
    return {
        "keys": [
            {
                "id": k.id,
                "code": k.code,
                "days": k.days,
                "is_used": k.is_used,
                "used_by_phone": k.used_by_phone,
                "created_at": k.created_at.strftime("%Y-%m-%d %H:%M") if k.created_at else "",
            }
            for k in keys
        ]
    }


@app.post("/api/redeem-key")
def redeem_activation_key(payload: RedeemKeyReq, db: Session = Depends(get_db)):
    phone = normalize_phone(payload.mobile or payload.phone or "")
    code = (payload.key_code or payload.code or "").strip().upper()
    if not code:
        raise HTTPException(status_code=400, detail="Activation key required")
    ak = db.query(ActivationKey).filter(ActivationKey.code == code).first()
    if not ak:
        raise HTTPException(status_code=404, detail="Invalid activation key")
    if ak.is_used:
        raise HTTPException(status_code=400, detail="Activation key already redeemed")

    user = _find_rider(db, rider_id=payload.rider_id, phone_raw=phone)
    if not user:
        if len(phone) < 10:
            raise HTTPException(status_code=400, detail="Valid 10-digit mobile number required")
        user = RiderUser(
            name=(payload.name or "").strip() or "Rider",
            phone=phone,
            password=phone[-4:],
            device_id=(payload.device_id or "").strip(),
        )
        db.add(user)
        db.commit()
        db.refresh(user)

    now = datetime.utcnow()
    base = user.sub_expires_at if (user.sub_expires_at and user.sub_expires_at > now) else now
    user.sub_expires_at = base + timedelta(days=ak.days)
    user.is_blocked = False
    ak.is_used = True
    ak.used_by_phone = user.phone
    ak.used_at = now
    db.commit()
    exp_iso, rem_sec, days_left = _expiry_meta(user.sub_expires_at, now)
    return {
        "status": "redeemed",
        "rider_id": user.id,
        "name": user.name,
        "phone": user.phone,
        "subscription_active": True,
        "plan_tier": user.plan_tier or "Normal",
        "days_added": ak.days,
        "days_left": days_left,
        "subscription_expires_at": exp_iso,
        "remaining_seconds": rem_sec,
    }


@app.post("/api/admin/payment-config")
def update_payment_config(payload: PaymentConfigReq, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    cfg = get_or_create_config(db)
    cfg.upi_id = payload.upi_id.strip()
    if payload.upi_name is not None:
        cfg.upi_name = payload.upi_name.strip() or "OrderBaaz Pro"
    if payload.upi_qr_url is not None:
        cfg.upi_qr_url = payload.upi_qr_url.strip()
    db.commit()
    return {
        "status": "saved",
        "upi_id": cfg.upi_id,
        "upi_name": cfg.upi_name,
        "upi_qr_url": cfg.upi_qr_url,
    }


@app.post("/api/admin/add-rider")
def admin_add_or_activate_rider(payload: AdminAddRiderReq, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    phone = _normalize_phone(payload.mobile or payload.phone or "")
    if len(phone) < 10:
        raise HTTPException(status_code=400, detail="Valid 10-digit mobile number required")
    name = (payload.name or "Rider").strip() or "Rider"
    days = max(1, int(payload.days or 30))
    tier = "VIP" if (payload.plan_tier or "").strip().upper() == "VIP" else "Normal"
    now = datetime.utcnow()
    user = db.query(RiderUser).filter(RiderUser.phone == phone).first()
    if user:
        if name and name != "Rider":
            user.name = name
        user.is_blocked = False
        user.plan_tier = tier
        base = user.sub_expires_at if (user.sub_expires_at and user.sub_expires_at > now) else now
        user.sub_expires_at = base + timedelta(days=days)
    else:
        user = RiderUser(
            name=name,
            phone=phone,
            password=(payload.password or "1234").strip() or "1234",
            city=(payload.city or "Jabalpur").strip() or "Jabalpur",
            plan_tier=tier,
            is_blocked=False,
            sub_expires_at=now + timedelta(days=days),
        )
        db.add(user)
    db.commit()
    db.refresh(user)
    rem_sec = max(0, int((user.sub_expires_at - now).total_seconds())) if user.sub_expires_at else 0
    return {
        "status": "activated",
        "rider_id": user.id,
        "name": user.name,
        "phone": user.phone,
        "plan_tier": user.plan_tier,
        "days_left": max(1, (rem_sec + 86399) // 86400) if rem_sec > 0 else 0,
        "subscription_expires_at": user.sub_expires_at.strftime("%Y-%m-%dT%H:%M:%SZ") if user.sub_expires_at else None,
        "remaining_seconds": rem_sec,
    }


@app.post("/api/admin/approve-payment/{payment_id}")
def approve_payment(payment_id: int, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    pr = db.query(PaymentRequest).filter(PaymentRequest.id == payment_id).first()
    if not pr:
        raise HTTPException(status_code=404, detail="Payment request not found")
    pr.status = "approved"
    user = db.query(RiderUser).filter(RiderUser.id == pr.rider_id).first()
    if user:
        now = datetime.utcnow()
        base = user.sub_expires_at if (user.sub_expires_at and user.sub_expires_at > now) else now
        user.sub_expires_at = base + timedelta(days=pr.days)
        user.is_blocked = False
        if "vip" in (pr.plan_name or "").lower():
            user.plan_tier = "VIP"
    db.commit()
    return {"status": "approved"}


@app.post("/api/admin/reject-payment/{payment_id}")
def reject_payment(payment_id: int, db: Session = Depends(get_db), _: None = Depends(verify_admin)):
    pr = db.query(PaymentRequest).filter(PaymentRequest.id == payment_id).first()
    if not pr:
        raise HTTPException(status_code=404, detail="Payment request not found")
    pr.status = "rejected"
    db.commit()
    return {"status": "rejected"}


@app.get("/", response_class=HTMLResponse)
def landing_page():
    return """
    <html><head><title>OrderBaaz Pro v4.0 — Turbo Back-to-Back Order Engine</title>
    <meta name="viewport" content="width=device-width, initial-scale=1"/>
    <style>body{background:#080C14;color:#fff;font-family:sans-serif;text-align:center;padding:40px 20px}
    .card{max-width:480px;margin:auto;background:#111827;padding:28px;border-radius:18px;border:1px solid #1f2937}
    .btn{display:inline-block;background:#00e676;color:#000;font-weight:700;padding:14px 26px;border-radius:12px;text-decoration:none;margin-top:18px}</style>
    </head><body><div class="card"><h1>⚡ OrderBaaz Pro v4.0</h1>
    <p>Notification Wake-Jump, Multi-Store Auto-Rotation, 0.1s Voice Auto-Picker (₹ + ₹/KM Filter) & Live Heat-Radar.</p>
    <a class="btn" href="/health">Server Status: ONLINE</a></div></body></html>
    """
