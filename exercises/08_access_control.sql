-- ============================================================
-- EXERCISE 8: ACCESS CONTROL
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ CREATE / ALTER / DROP USER
--   ✓ CREATE ROLE, GRANT, REVOKE
--   ✓ SHOW GRANTS, SHOW CREATE USER
--   ✓ Row policies
--   ✓ Quotas
--   ✓ Settings profiles
-- ============================================================
--
-- NOTE: Access control DDL requires the `default` user (or another
-- admin user with ACCESS MANAGEMENT privileges). Run this file with:
--   docker exec -i clickhouse-server clickhouse-client --multiquery \
--     < exercises/08_access_control.sql
-- (no -u developer flag — uses the default user)
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first.

-- ─────────────────────────────────────────────
-- 8.1  CREATE / ALTER / DROP USER
-- ─────────────────────────────────────────────

-- Create a user with a plaintext password (SHA256 hashed internally)
CREATE USER IF NOT EXISTS analyst
    IDENTIFIED WITH sha256_password BY 'analyst_pass_123'
    DEFAULT DATABASE exam_practice;

-- Create a user restricted to localhost only
CREATE USER IF NOT EXISTS etl_bot
    IDENTIFIED WITH sha256_password BY 'etl_secret'
    HOST LOCAL;

-- Create a user allowed from a specific IP range
CREATE USER IF NOT EXISTS remote_reader
    IDENTIFIED WITH sha256_password BY 'remote_pass'
    HOST IP '10.0.0.0/8';

-- Alter a user: change password
ALTER USER analyst
    IDENTIFIED WITH sha256_password BY 'new_analyst_pass';

-- Alter a user: change allowed hosts
ALTER USER remote_reader
    HOST IP '10.0.0.0/8', IP '172.16.0.0/12';

-- View all users
SELECT name, host_ip, host_names, default_database
FROM system.users
WHERE name IN ('analyst', 'etl_bot', 'remote_reader', 'developer');

-- SHOW CREATE USER shows the full definition:
SHOW CREATE USER analyst;

-- TIP: ClickHouse supports multiple auth types:
-- sha256_password, double_sha1_password, plaintext_password,
-- ldap, kerberos, ssl_certificate. The exam usually tests
-- sha256_password and the HOST clause.


-- ─────────────────────────────────────────────
-- 8.2  ROLES, GRANT, REVOKE
-- ─────────────────────────────────────────────

-- Create roles
CREATE ROLE IF NOT EXISTS readonly_role;
CREATE ROLE IF NOT EXISTS analyst_role;
CREATE ROLE IF NOT EXISTS etl_role;

-- Grant SELECT on the entire exam_practice database to readonly_role
GRANT SELECT ON exam_practice.* TO readonly_role;

-- Grant SELECT + INSERT on specific tables to analyst_role
GRANT SELECT, INSERT ON exam_practice.sales_orders TO analyst_role;
GRANT SELECT, INSERT ON exam_practice.web_events TO analyst_role;
GRANT SELECT ON exam_practice.country_info TO analyst_role;

-- Grant broader privileges to etl_role
GRANT SELECT, INSERT, ALTER, CREATE TABLE, DROP TABLE
    ON exam_practice.* TO etl_role;

-- Assign roles to users
GRANT readonly_role TO analyst;
GRANT analyst_role TO analyst;       -- a user can have multiple roles
GRANT etl_role TO etl_bot;

-- Set a default role (automatically activated on login)
SET DEFAULT ROLE readonly_role, analyst_role TO analyst;
SET DEFAULT ROLE etl_role TO etl_bot;

-- TIP: Privileges cascade:
--   GRANT ALL ON *.* — full server-wide access
--   GRANT SELECT ON db.* — SELECT on all tables in a database
--   GRANT INSERT ON db.table — INSERT on one table only

-- Grant with GRANT OPTION: allows the grantee to pass the privilege on
GRANT SELECT ON exam_practice.country_info TO analyst_role WITH GRANT OPTION;

-- Revoke a specific privilege
REVOKE INSERT ON exam_practice.web_events FROM analyst_role;


-- ─────────────────────────────────────────────
-- 8.3  SHOW GRANTS and introspection
-- ─────────────────────────────────────────────

-- Show grants for a user
SHOW GRANTS FOR analyst;

-- Show grants for a role
SHOW GRANTS FOR readonly_role;

-- System tables for access control
SELECT * FROM system.grants WHERE user_name = 'analyst' OR role_name IN ('readonly_role', 'analyst_role');

-- List all roles
SELECT name FROM system.roles;

-- List role assignments
SELECT * FROM system.role_grants WHERE user_name IN ('analyst', 'etl_bot');


-- ─────────────────────────────────────────────
-- 8.4  Row Policies
-- ─────────────────────────────────────────────

-- Row policies restrict which rows a user can see.
-- Scenario: the analyst should only see orders from the US and Canada.

CREATE ROW POLICY IF NOT EXISTS us_canada_only
    ON exam_practice.sales_orders
    FOR SELECT
    USING shipping_country IN ('United States', 'Canada')
    TO analyst;

-- TIP: Without a permissive policy, a user with SELECT access sees ALL rows.
-- Once ANY row policy exists for a table+user, only rows matching the
-- policy's USING clause are visible. Multiple policies are OR'd together.

-- Create a restrictive policy (further limits what permissive policies allow)
-- Restrictive policies are AND'd with permissive policies.
CREATE ROW POLICY IF NOT EXISTS no_returned_orders
    ON exam_practice.sales_orders
    AS RESTRICTIVE
    FOR SELECT
    USING is_returned = 0
    TO analyst;

-- Verify row policies
SELECT * FROM system.row_policies
WHERE database = 'exam_practice' AND table = 'sales_orders';

-- TIP: Row policies only affect SELECT. INSERT/UPDATE/DELETE are not filtered.
-- To test: connect as analyst and run:
--   SELECT count() FROM exam_practice.sales_orders;
-- (should return only US/Canada non-returned orders)


-- ─────────────────────────────────────────────
-- 8.5  Quotas
-- ─────────────────────────────────────────────

-- Quotas limit resource consumption per user over a time interval.
-- Scenario: limit the analyst to 100 queries and 10M rows read per hour.

CREATE QUOTA IF NOT EXISTS analyst_quota
    FOR INTERVAL 1 HOUR
        MAX QUERIES 100,
        MAX READ ROWS 10000000,
        MAX RESULT ROWS 1000000,
        MAX EXECUTION TIME 60
    TO analyst;

-- You can define multiple intervals in a single quota:
CREATE QUOTA IF NOT EXISTS etl_quota
    FOR INTERVAL 1 HOUR
        MAX QUERIES 500
    FOR INTERVAL 1 DAY
        MAX READ ROWS 1000000000
    TO etl_bot;

-- View quota definitions
SELECT * FROM system.quotas;

-- View current quota usage
SELECT * FROM system.quota_usage;

-- TIP: Quota limits are checked at query time. If a query exceeds
-- MAX EXECUTION TIME or MAX READ ROWS, it is terminated with an error.
-- QUERIES counts finished + failed queries in the interval.


-- ─────────────────────────────────────────────
-- 8.6  Settings Profiles
-- ─────────────────────────────────────────────

-- Settings profiles apply server settings to users/roles automatically.
-- Scenario: make the analyst read-only with limited memory.

CREATE SETTINGS PROFILE IF NOT EXISTS analyst_profile
    SETTINGS
        max_memory_usage = 1000000000       -- 1 GB max memory per query
        MIN 100000000                       -- at least 100 MB (can't set lower)
        MAX 2000000000,                     -- at most 2 GB (can't set higher)
        max_execution_time = 30,            -- 30 second query timeout
        readonly = 1                        -- read-only mode (no INSERT/ALTER)
    TO analyst;

-- Create a profile for ETL with higher limits
CREATE SETTINGS PROFILE IF NOT EXISTS etl_profile
    SETTINGS
        max_memory_usage = 10000000000,     -- 10 GB
        max_threads = 4,                    -- limit parallelism
        max_execution_time = 300            -- 5 minutes
    TO etl_bot;

-- View profiles
SELECT * FROM system.settings_profiles;

-- View settings applied by profiles
SELECT * FROM system.settings_profile_elements;

-- TIP: readonly levels:
--   0 = full access (default)
--   1 = only SELECT, SHOW, DESCRIBE, EXISTS, EXPLAIN (no writes)
--   2 = like 1, but also allows SET to change settings within profile bounds

-- TIP: Settings profiles can INHERIT from other profiles:
-- CREATE SETTINGS PROFILE child_profile
--     SETTINGS INHERIT parent_profile, max_threads = 2;


-- ─────────────────────────────────────────────
-- 8.7  Cleanup (optional)
-- ─────────────────────────────────────────────

-- Uncomment to clean up all access control objects created in this exercise:
-- DROP ROW POLICY IF EXISTS us_canada_only ON exam_practice.sales_orders;
-- DROP ROW POLICY IF EXISTS no_returned_orders ON exam_practice.sales_orders;
-- DROP QUOTA IF EXISTS analyst_quota;
-- DROP QUOTA IF EXISTS etl_quota;
-- DROP SETTINGS PROFILE IF EXISTS analyst_profile;
-- DROP SETTINGS PROFILE IF EXISTS etl_profile;
-- DROP USER IF EXISTS analyst;
-- DROP USER IF EXISTS etl_bot;
-- DROP USER IF EXISTS remote_reader;
-- DROP ROLE IF EXISTS readonly_role;
-- DROP ROLE IF EXISTS analyst_role;
-- DROP ROLE IF EXISTS etl_role;


-- ─────────────────────────────────────────────
-- 8.8  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 8.A:
-- Create a user called `dashboard_viewer` with password 'view_only'.
-- Create a role called `dashboard_role` with SELECT on exam_practice.*.
-- Assign the role and set it as default.
-- Verify with SHOW GRANTS.

-- CHALLENGE 8.B:
-- Create a row policy on exam_practice.web_events that limits
-- `dashboard_viewer` to only see events where event_type = 'page_view'.
-- Verify by querying system.row_policies.

-- CHALLENGE 8.C:
-- Create a quota for `dashboard_viewer` that limits them to
-- 50 queries per hour and 5M rows read per hour.
-- Then create a settings profile that enforces readonly = 1
-- and max_memory_usage = 500MB. Apply both to the user.

-- CHALLENGE 8.D:
-- Create a role hierarchy: `junior_analyst` inherits from `readonly_role`
-- but additionally has INSERT on exam_practice.sales_summary only.
-- Hint: GRANT role TO role is valid syntax.
