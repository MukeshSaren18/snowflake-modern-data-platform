#!/usr/bin/env python3
"""Generate synthetic European insurance policy, broker, policyholder, and claims CSV batches.

Produces:
  - day1/: Initial baseline load (brokers, policyholders, policies, claims)
  - day2/: Incremental change batch with policyholder address/tier updates (for SCD Type 2),
           new policies, and new claims (including a few edge-case records for data quality checks).
"""
import csv
import os
import random
from datetime import date, datetime, timedelta

SEED = 42
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sample")

FIRST_NAMES = [
    "Aoife", "Cian", "Niamh", "Liam", "Siobhan", "Conor", "Lukas", "Hannah",
    "Jonas", "Mia", "Felix", "Emma", "Sean", "Orla", "Paul", "Clara",
    "Eoin", "Maeve", "Leon", "Sofia",
]
LAST_NAMES = [
    "Murphy", "Kelly", "O'Sullivan", "Walsh", "Byrne", "Ryan", "Mueller", "Schmidt",
    "Schneider", "Fischer", "Weber", "Meyer", "Doyle", "McCarthy", "Gallagher", "Wagner",
    "Becker", "Hoffmann", "O'Connor", "Keller",
]
CITIES = [
    ("Dublin", "IE"), ("Cork", "IE"), ("Galway", "IE"), ("Limerick", "IE"),
    ("Frankfurt", "DE"), ("Munich", "DE"), ("Cologne", "DE"), ("Hamburg", "DE"),
]
PRODUCT_TYPES = [
    ("UNIT_LINKED_PENSION", 150000, 500000),
    ("LIFE_PROTECTION", 100000, 750000),
    ("SAVINGS_PLAN", 25000, 200000),
    ("INCOME_PROTECTION", 50000, 300000),
]
RISK_TIERS = ["LOW", "STANDARD", "ELEVATED"]
CLAIM_TYPES = ["MATURITY", "CRITICAL_ILLNESS", "INCOME_LOSS", "DEATH_BENEFIT", "PARTIAL_SURRENDER"]
CLAIM_STATUSES = ["SUBMITTED", "UNDER_REVIEW", "APPROVED", "PAID", "REJECTED"]


def write_csv(path: str, fieldnames: list[str], rows: list[dict]) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def generate_dataset(
    out_dir: str = OUT_DIR,
    n_brokers: int = 12,
    n_policyholders: int = 100,
    n_policies: int = 160,
    n_claims: int = 80,
) -> dict:
    rng = random.Random(SEED)
    day1_ts = "2026-11-01T08:00:00Z"
    day2_ts = "2026-11-02T08:00:00Z"

    # 1. Brokers
    brokers = []
    for i in range(1, n_brokers + 1):
        city, country = CITIES[(i - 1) % len(CITIES)]
        brokers.append({
            "broker_id": f"BRK-{i:04d}",
            "broker_name": f"{city} Independent Financial Partners {i}",
            "region": city,
            "country_code": country,
            "commission_rate": round(rng.uniform(0.025, 0.065), 4),
            "active_flag": "Y",
            "updated_at": day1_ts,
        })

    # 2. Policyholders (Day 1)
    policyholders_d1 = []
    for i in range(1, n_policyholders + 1):
        fn = rng.choice(FIRST_NAMES)
        ln = rng.choice(LAST_NAMES)
        city, country = rng.choice(CITIES)
        clean_ln = ln.lower().replace("'", "")
        email = f"{fn.lower()}.{clean_ln}.{i}@example-mail.eu"
        phone = f"+353-87-{rng.randint(1000000, 9999999)}" if country == "IE" else f"+49-170-{rng.randint(1000000, 9999999)}"
        iban = f"{country}29AIBK{rng.randint(10000000000000, 99999999999999)}"
        dob = date(rng.randint(1958, 1998), rng.randint(1, 12), rng.randint(1, 28))
        policyholders_d1.append({
            "policyholder_id": f"PH-{i:05d}",
            "first_name": fn,
            "last_name": ln,
            "email": email,
            "phone": phone,
            "iban": iban,
            "date_of_birth": dob.isoformat(),
            "city": city,
            "country_code": country,
            "risk_tier": rng.choices(RISK_TIERS, weights=[0.35, 0.50, 0.15])[0],
            "updated_at": day1_ts,
        })

    # 3. Policies (Day 1)
    policies_d1 = []
    for i in range(1, n_policies + 1):
        ph = rng.choice(policyholders_d1)
        brk = rng.choice(brokers)
        prod, min_sa, max_sa = rng.choice(PRODUCT_TYPES)
        start_dt = date(rng.randint(2019, 2025), rng.randint(1, 12), rng.randint(1, 28))
        end_dt = start_dt + timedelta(days=365 * rng.randint(5, 25))
        sum_assured = round(rng.uniform(min_sa, max_sa), 2)
        annual_premium = round(sum_assured * rng.uniform(0.012, 0.045), 2)
        policies_d1.append({
            "policy_id": f"POL-{i:06d}",
            "policyholder_id": ph["policyholder_id"],
            "broker_id": brk["broker_id"],
            "product_type": prod,
            "policy_status": rng.choices(["ACTIVE", "PAID_UP", "LAPSED"], weights=[0.82, 0.12, 0.06])[0],
            "currency": "EUR",
            "sum_assured": sum_assured,
            "annual_premium": annual_premium,
            "start_date": start_dt.isoformat(),
            "maturity_date": end_dt.isoformat(),
            "updated_at": day1_ts,
        })

    # 4. Claims (Day 1)
    claims_d1 = []
    for i in range(1, n_claims + 1):
        pol = rng.choice(policies_d1)
        pol_start = date.fromisoformat(pol["start_date"])
        claim_dt = min(date(2026, 10, 31), pol_start + timedelta(days=rng.randint(90, 1200)))
        claim_amt = round(pol["sum_assured"] * rng.uniform(0.05, 0.65), 2)
        claims_d1.append({
            "claim_id": f"CLM-{i:06d}",
            "policy_id": pol["policy_id"],
            "policyholder_id": pol["policyholder_id"],
            "claim_type": rng.choice(CLAIM_TYPES),
            "claim_status": rng.choice(CLAIM_STATUSES),
            "claim_amount": claim_amt,
            "currency": "EUR",
            "claim_date": claim_dt.isoformat(),
            "updated_at": day1_ts,
        })

    # 5. Day 2 Incremental Batch (triggers Snowpipe -> Streams -> Tasks -> SCD Type 2)
    # 15 existing policyholders change city or risk_tier + 5 brand-new policyholders
    policyholders_d2 = []
    for ph in policyholders_d1[:15]:
        updated = dict(ph)
        new_city, new_country = rng.choice([c for c in CITIES if c[0] != ph["city"]])
        updated["city"] = new_city
        updated["country_code"] = new_country
        updated["risk_tier"] = rng.choice([t for t in RISK_TIERS if t != ph["risk_tier"]])
        updated["updated_at"] = day2_ts
        policyholders_d2.append(updated)

    for i in range(n_policyholders + 1, n_policyholders + 6):
        fn = rng.choice(FIRST_NAMES)
        ln = rng.choice(LAST_NAMES)
        city, country = rng.choice(CITIES)
        clean_ln = ln.lower().replace("'", "")
        policyholders_d2.append({
            "policyholder_id": f"PH-{i:05d}",
            "first_name": fn,
            "last_name": ln,
            "email": f"{fn.lower()}.{clean_ln}.{i}@example-mail.eu",
            "phone": f"+353-86-{rng.randint(1000000, 9999999)}",
            "iban": f"{country}29AIBK{rng.randint(10000000000000, 99999999999999)}",
            "date_of_birth": date(rng.randint(1970, 2000), rng.randint(1, 12), rng.randint(1, 28)).isoformat(),
            "city": city,
            "country_code": country,
            "risk_tier": "STANDARD",
            "updated_at": day2_ts,
        })

    # 10 new claims on Day 2 (including status updates on 5 existing claims)
    claims_d2 = []
    for clm in claims_d1[:5]:
        upd = dict(clm)
        upd["claim_status"] = "PAID"
        upd["updated_at"] = day2_ts
        claims_d2.append(upd)

    for i in range(n_claims + 1, n_claims + 11):
        pol = rng.choice(policies_d1)
        claim_amt = round(pol["sum_assured"] * rng.uniform(0.05, 0.50), 2)
        claims_d2.append({
            "claim_id": f"CLM-{i:06d}",
            "policy_id": pol["policy_id"],
            "policyholder_id": pol["policyholder_id"],
            "claim_type": rng.choice(CLAIM_TYPES),
            "claim_status": "SUBMITTED",
            "claim_amount": claim_amt,
            "currency": "EUR",
            "claim_date": "2026-11-02",
            "updated_at": day2_ts,
        })

    write_csv(os.path.join(out_dir, "day1", "brokers.csv"), list(brokers[0].keys()), brokers)
    write_csv(os.path.join(out_dir, "day1", "policyholders.csv"), list(policyholders_d1[0].keys()), policyholders_d1)
    write_csv(os.path.join(out_dir, "day1", "policies.csv"), list(policies_d1[0].keys()), policies_d1)
    write_csv(os.path.join(out_dir, "day1", "claims.csv"), list(claims_d1[0].keys()), claims_d1)

    write_csv(os.path.join(out_dir, "day2", "policyholders_delta.csv"), list(policyholders_d2[0].keys()), policyholders_d2)
    write_csv(os.path.join(out_dir, "day2", "claims_delta.csv"), list(claims_d2[0].keys()), claims_d2)

    return {
        "brokers": len(brokers),
        "policyholders_day1": len(policyholders_d1),
        "policies_day1": len(policies_d1),
        "claims_day1": len(claims_d1),
        "policyholders_day2_delta": len(policyholders_d2),
        "claims_day2_delta": len(claims_d2),
    }


if __name__ == "__main__":
    summary = generate_dataset()
    print(f"Generated synthetic insurance dataset at {OUT_DIR}:")
    for k, v in summary.items():
        print(f"  - {k}: {v} rows")
