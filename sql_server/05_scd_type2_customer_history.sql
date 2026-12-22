/* ============================================================================
   05_scd_type2_customer_history.sql
   Corporate Problem : Finance needs accurate point-in-time reporting when a
                       customer upgrades from Mid-Market -> Enterprise or changes
                       credit limits mid-year (overwrite destroys history).
   SQL Techniques    : SCD Type 2 expire-and-insert pattern using MERGE OUTPUT
                       inside an atomic transaction.
   Author            : Nissar F (@nissar6878)
   ============================================================================ */

USE CorporateAnalytics_SQL;
GO

IF OBJECT_ID(N'analytics.dim_customer_scd2', N'U') IS NULL
BEGIN
    CREATE TABLE analytics.dim_customer_scd2 (
        customer_sk       INT IDENTITY(1,1) PRIMARY KEY,
        customer_id       VARCHAR(10)       NOT NULL,
        customer_name     NVARCHAR(150)     NOT NULL,
        region            NVARCHAR(40)      NOT NULL,
        customer_tier     VARCHAR(20)       NOT NULL,
        credit_limit_usd  DECIMAL(18,2)     NOT NULL,
        row_hash          VARBINARY(32)     NOT NULL,
        effective_from    DATETIME2(3)      NOT NULL,
        effective_to      DATETIME2(3)      NULL,
        is_current        BIT               NOT NULL DEFAULT 1
    );
    CREATE UNIQUE INDEX ux_dim_cust_scd2_current
        ON analytics.dim_customer_scd2 (customer_id)
        WHERE is_current = 1;
END;
GO

CREATE OR ALTER PROCEDURE analytics.usp_sync_customer_scd2
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @NowUtc DATETIME2(3) = SYSUTCDATETIME();

    BEGIN TRY
        BEGIN TRAN;

        -- Step 1: Capture changed rows via MERGE OUTPUT, expiring old versions
        DECLARE @NewVersions TABLE (
            customer_id       VARCHAR(10),
            customer_name     NVARCHAR(150),
            region            NVARCHAR(40),
            customer_tier     VARCHAR(20),
            credit_limit_usd  DECIMAL(18,2),
            row_hash          VARBINARY(32)
        );

        ;WITH SourceHashed AS (
            SELECT
                customer_id,
                customer_name,
                region,
                customer_tier,
                credit_limit_usd,
                HASHBYTES('SHA2_256',
                    CONCAT_WS('|', customer_name, region, customer_tier, CAST(credit_limit_usd AS VARCHAR(30)))
                ) AS row_hash
            FROM analytics.customers
        )
        INSERT INTO @NewVersions (customer_id, customer_name, region, customer_tier, credit_limit_usd, row_hash)
        SELECT
            src.customer_id,
            src.customer_name,
            src.region,
            src.customer_tier,
            src.credit_limit_usd,
            src.row_hash
        FROM SourceHashed src
        LEFT JOIN analytics.dim_customer_scd2 tgt
            ON tgt.customer_id = src.customer_id AND tgt.is_current = 1
        WHERE tgt.customer_id IS NULL          -- Brand new customer
           OR tgt.row_hash <> src.row_hash;    -- Tracked attribute changed

        -- Expire old active rows for modified customers
        UPDATE tgt
        SET tgt.effective_to = @NowUtc,
            tgt.is_current   = 0
        FROM analytics.dim_customer_scd2 tgt
        INNER JOIN @NewVersions nv ON nv.customer_id = tgt.customer_id
        WHERE tgt.is_current = 1;

        -- Insert new current rows
        INSERT INTO analytics.dim_customer_scd2 (
            customer_id, customer_name, region, customer_tier,
            credit_limit_usd, row_hash, effective_from, effective_to, is_current
        )
        SELECT
            customer_id, customer_name, region, customer_tier,
            credit_limit_usd, row_hash, @NowUtc, NULL, 1
        FROM @NewVersions;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH;
END;
GO
