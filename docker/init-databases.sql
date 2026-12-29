-- Runs once when the PostgreSQL data volume is first created.
-- Each microservice gets its own database; they communicate ONLY via Kafka events.
CREATE DATABASE authservice;
CREATE DATABASE userservice;
CREATE DATABASE expenseservice;
