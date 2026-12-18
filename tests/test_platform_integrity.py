"""Automated integrity tests for the Snowflake Insurance Data Platform repository."""
import csv
import os
import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read_csv(rel_path: str) -> list[dict]:
    with open(os.path.join(ROOT, rel_path), encoding="utf-8") as f:
        return list(csv.DictReader(f))


def test_synthetic_day1_and_day2_datasets():
    brokers = read_csv("data/sample/day1/brokers.csv")
    ph_d1 = read_csv("data/sample/day1/policyholders.csv")
    policies = read_csv("data/sample/day1/policies.csv")
    claims_d1 = read_csv("data/sample/day1/claims.csv")
    ph_d2 = read_csv("data/sample/day2/policyholders_delta.csv")
    claims_d2 = read_csv("data/sample/day2/claims_delta.csv")

    assert len(brokers) == 12
    assert len(ph_d1) == 100
    assert len(policies) == 160
    assert len(claims_d1) == 80
    assert len(ph_d2) == 20
    assert len(claims_d2) == 15

    # Verify SCD Type 2 delta actually mutates existing policyholders
    d1_map = {r["policyholder_id"]: r for r in ph_d1}
    mutated = [
        r for r in ph_d2
        if r["policyholder_id"] in d1_map
        and (r["city"] != d1_map[r["policyholder_id"]]["city"]
             or r["risk_tier"] != d1_map[r["policyholder_id"]]["risk_tier"])
    ]
    assert len(mutated) == 15

    # Verify referential integrity: every policy references valid policyholder and broker
    broker_ids = {r["broker_id"] for r in brokers}
    for pol in policies:
        assert pol["policyholder_id"] in d1_map
        assert pol["broker_id"] in broker_ids
        assert pol["maturity_date"] > pol["start_date"]

    # Verify claims never exceed policy sum_assured
    pol_map = {r["policy_id"]: float(r["sum_assured"]) for r in policies}
    for clm in claims_d1 + claims_d2:
        assert clm["policy_id"] in pol_map
        amt = float(clm["claim_amount"])
        assert 0 < amt <= pol_map[clm["policy_id"]]


def test_snowflake_sql_modules_cover_all_claims():
    expected = {
        "sql/01_setup_db_and_warehouses.sql": ["CREATE DATABASE", "DATA_RETENTION_TIME_IN_DAYS", "CREATE WAREHOUSE"],
        "sql/02_rbac_roles_and_grants.sql": ["INS_LOADER", "INS_TRANSFORMER", "INS_ANALYST", "INS_PII_ADMIN", "FUTURE TABLES"],
        "sql/03_snowpipe_azure_ingest.sql": ["STORAGE INTEGRATION", "NOTIFICATION INTEGRATION", "CREATE OR REPLACE PIPE", "AUTO_INGEST = TRUE", "COPY INTO"],
        "sql/04_streams_tasks_scd2.sql": ["CREATE OR REPLACE STREAM", "CREATE OR REPLACE TASK", "SYSTEM$STREAM_HAS_DATA", "MERGE INTO", "is_current"],
        "sql/05_dynamic_data_masking.sql": ["CREATE OR REPLACE MASKING POLICY", "MASK_EMAIL", "MASK_PHONE", "INS_PII_ADMIN", "SET MASKING POLICY"],
        "sql/06_time_travel_and_cloning.sql": ["BEFORE (STATEMENT =>", "UNDROP TABLE", "CLONE INSURANCE_DB.ANALYTICS"],
    }
    for rel_path, tokens in expected.items():
        content = open(os.path.join(ROOT, rel_path), encoding="utf-8").read()
        for token in tokens:
            assert token in content, f"Missing '{token}' in {rel_path}"


def test_dbt_and_github_yaml_files_parse_cleanly():
    yaml_files = [
        "dbt_project/dbt_project.yml",
        "dbt_project/packages.yml",
        "dbt_project/models/staging/_sources.yml",
        "dbt_project/models/staging/_stg_models.yml",
        "dbt_project/models/marts/_mart_models.yml",
        ".github/workflows/ci_validate.yml",
        ".github/workflows/dbt_snowflake_ci.yml",
    ]
    for rel_path in yaml_files:
        parsed = yaml.safe_load(open(os.path.join(ROOT, rel_path), encoding="utf-8"))
        assert isinstance(parsed, dict), f"Invalid YAML root in {rel_path}"
