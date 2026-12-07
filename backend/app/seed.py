"""Seed demo data: realistic Pakistani intercity statuses.

Run: python -m app.seed
Uses DATABASE_URL (MySQL) or falls back to the default. Safe to run
twice — it wipes the demo users first.
"""
from datetime import datetime, timedelta

from .database import Base, SessionLocal, engine
from .models import RideStatus, User

USERS = [
    ("Ayesha Khan", "03011234567", "Lahore", True),
    ("Bilal Ahmed", "03219876543", "Karachi", True),
    ("Sara Malik", "03335550123", "Islamabad", False),
    ("Usman Tariq", "03457778899", "Rawalpindi", True),
    ("Hina Raza", "03005551234", "Islamabad", True),
    ("Ali Raza", "03112223344", "Lahore", False),
]

STATUSES = [
    # (user index, origin, destination, hours ahead, notes, limit, vehicle, fare_split, accepts_package, package_terms)
    (0, "DHA Phase 5, Lahore", "Rawalpindi", 27, "Going to Rawalpindi tomorrow at 3 PM. Splitting fuel, one seat free.", 2, "Honda City", True, False, ""),
    (1, "Gulshan-e-Iqbal, Karachi", "Hyderabad", 5, "Morning run to Hyderabad, leaving after Fajr. Boot space free for one parcel.", 3, "Suzuki Swift", True, True, "Boot space for one parcel up to 15 kg. No fragile items, please."),
    (2, "F-7, Islamabad", "Murree", 48, "Weekend Murree trip, looking for one companion. Women only, please.", 1, None, False, False, ""),
    (3, "Satellite Town, Rawalpindi", "Lahore", 31, "Driving to Lahore, two seats free. Can pick up near Faizabad.", 2, "Toyota Corolla", True, False, ""),
    (4, "H-12, Islamabad", "Lahore", 72, "Heading home to Lahore after exams. No vehicle, happy to split a car.", 1, None, False, True, "Small parcel welcome if it fits in the boot."),
    (5, "Gulberg, Lahore", "Multan", 25, "First trip on CO-Ride, going to Multan to see family.", 2, None, False, False, ""),
]


def seed() -> None:
    Base.metadata.create_all(bind=engine)
    db = SessionLocal()
    try:
        for name, _, _, _ in USERS:
            db.query(User).filter(User.name == name).delete()
        db.commit()
        users = []
        for name, phone, city, verified in USERS:
            user = User(
                name=name,
                phone=phone,
                city=city,
                photo_url=f"https://example.com/photos/{name.split()[0].lower()}.jpg",
                is_verified=verified,
                is_phone_verified=True,
                rating=4.5,
                rating_count=5,
                trip_count=6,
            )
            user.is_profile_complete = user.profile_complete
            db.add(user)
            users.append(user)
        db.commit()
        now = datetime.utcnow()
        for (ui, origin, dest, hours, notes, limit, vehicle, fare, pkg, terms) in STATUSES:
            db.add(
                RideStatus(
                    user_id=users[ui].id,
                    origin_text=origin,
                    destination_text=dest,
                    departure_time=now + timedelta(hours=hours),
                    notes=notes,
                    companion_limit=limit,
                    has_vehicle=vehicle is not None,
                    vehicle_details=vehicle,
                    fare_split=fare,
                    accepts_package=pkg,
                    package_terms=terms,
                )
            )
        db.commit()
        print(f"Seeded {len(users)} users and {len(STATUSES)} statuses.")
    finally:
        db.close()


if __name__ == "__main__":
    seed()
