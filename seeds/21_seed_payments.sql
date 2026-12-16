USE CommerceDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- PAYMENTS SEED DATA
--------------------------------------------------

DECLARE @Now DATETIME2(0) = SYSUTCDATETIME();

DECLARE @InsertedRecords INT = 0;

BEGIN TRY

    BEGIN TRANSACTION;

    --------------------------------------------------
    -- 01. PAYMENT SEED DEFINITION
    --------------------------------------------------

    DECLARE @PaymentSeed TABLE
    (
        PaymentNumber NVARCHAR(50) PRIMARY KEY,
        OrderNumber NVARCHAR(50) NOT NULL,
        PaymentMethodCode VARCHAR(30) NOT NULL,
        PaymentPercentage DECIMAL(5,2) NOT NULL,
        ExpectedOrderStatus VARCHAR(20) NOT NULL,
        TargetPaymentStatus VARCHAR(25) NOT NULL,
        Notes NVARCHAR(1000) NULL
    );

    INSERT INTO @PaymentSeed
    VALUES

    (
        N'PAY-0001',
        N'ORD-0001',
        'BANK_TRANSFER',
        100,
        'PENDING',
        'PENDING',
        N'Awaiting bank transfer confirmation.'
    ),

    (
        N'PAY-0002',
        N'ORD-0002',
        'CREDIT_CARD',
        100,
        'CONFIRMED',
        'AUTHORIZED',
        N'Credit card authorization scenario.'
    ),

    (
        N'PAY-0003',
        N'ORD-0003',
        'CREDIT_CARD',
        100,
        'PROCESSING',
        'PARTIALLY_CAPTURED',
        N'Partial payment capture scenario.'
    ),

    (
        N'PAY-0004',
        N'ORD-0004',
        'DEBIT_CARD',
        100,
        'SHIPPED',
        'CAPTURED',
        N'Successful debit card payment.'
    ),

    (
        N'PAY-0005',
        N'ORD-0005',
        'CASH_ON_DELIVERY',
        100,
        'DELIVERED',
        'CAPTURED',
        N'Payment collected upon delivery.'
    ),

    (
        N'PAY-0006',
        N'ORD-0006',
        'CREDIT_CARD',
        100,
        'COMPLETED',
        'CAPTURED',
        N'Successful credit card payment.'
    ),

    (
        N'PAY-0007',
        N'ORD-0007',
        'CREDIT_CARD',
        100,
        'CANCELLED',
        'CANCELLED',
        N'Payment cancelled following order cancellation.'
    ),

    (
        N'PAY-0008',
        N'ORD-0008',
        'CREDIT_CARD',
        60,
        'COMPLETED',
        'CAPTURED',
        N'Split payment - credit card portion.'
    ),

    (
        N'PAY-0009',
        N'ORD-0008',
        'BANK_TRANSFER',
        40,
        'COMPLETED',
        'CAPTURED',
        N'Split payment - bank transfer portion.'
    ),

    (
        N'PAY-0010',
        N'ORD-0009',
        'CREDIT_CARD',
        100,
        'RETURNED',
        'REFUNDED',
        N'Full refund following product return.'
    ),

    (
        N'PAY-0011',
        N'ORD-0010',
        'DIGITAL_WALLET',
        100,
        'PENDING',
        'FAILED',
        N'Failed digital wallet payment attempt.'
    ),

    (
        N'PAY-0012',
        N'ORD-0010',
        'CREDIT_CARD',
        100,
        'PENDING',
        'PENDING',
        N'New payment attempt following failure.'
    );


    --------------------------------------------------
    -- 02. VALIDATE REQUIRED ORDERS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @PaymentSeed AS S

        LEFT JOIN dbo.Orders AS O
            ON S.OrderNumber = O.OrderNumber

        WHERE O.OrderId IS NULL
    )
    BEGIN

        THROW 53101,
              'Required seed orders are missing.',
              1;

    END;


    --------------------------------------------------
    -- 03. VALIDATE PAYMENT METHODS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @PaymentSeed AS S

        LEFT JOIN dbo.PaymentMethods AS PM

            ON S.PaymentMethodCode =
               PM.PaymentMethodCode

        WHERE PM.PaymentMethodId IS NULL
    )
    BEGIN

        THROW 53102,
              'Required payment methods are missing.',
              1;

    END;


    --------------------------------------------------
    -- 04. PREPARE RESOLVED PAYMENT DATA
    --------------------------------------------------

    DECLARE @ResolvedPayments TABLE
    (
        PaymentNumber NVARCHAR(50) PRIMARY KEY,
        OrderId BIGINT NOT NULL,
        PaymentMethodId INT NOT NULL,
        CurrencyCode CHAR(3) NOT NULL,
        PaymentAmount DECIMAL(19,2) NOT NULL,
        ProviderName NVARCHAR(100) NULL,
        ProviderPaymentId NVARCHAR(150) NULL,
        CreatedByUserId INT NULL,
        Notes NVARCHAR(1000) NULL
    );

    INSERT INTO @ResolvedPayments
    SELECT

        S.PaymentNumber,

        O.OrderId,

        PM.PaymentMethodId,

        O.CurrencyCode,

        CAST
        (
            CASE

                WHEN S.PaymentNumber = N'PAY-0009'

                    THEN O.TotalAmount
                         - ROUND(O.TotalAmount * 0.60, 2)

                ELSE ROUND
                (
                    O.TotalAmount
                    * S.PaymentPercentage / 100.0,
                    2
                )

            END

            AS DECIMAL(19,2)

        ) AS PaymentAmount,

        CASE

            WHEN PM.IsOnlinePayment = 1
                THEN N'DemoPaymentProvider'

            ELSE NULL

        END AS ProviderName,

        CASE

            WHEN PM.IsOnlinePayment = 1
                THEN CONCAT
                (
                    N'DEMO-',
                    S.PaymentNumber
                )

            ELSE NULL

        END AS ProviderPaymentId,

        O.CreatedByUserId,

        S.Notes

    FROM @PaymentSeed AS S

    INNER JOIN dbo.Orders AS O

        ON S.OrderNumber = O.OrderNumber

    INNER JOIN dbo.PaymentMethods AS PM

        ON S.PaymentMethodCode =
           PM.PaymentMethodCode;


    --------------------------------------------------
    -- 05. VALIDATE PAYMENT AMOUNTS
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM @ResolvedPayments

        WHERE PaymentAmount <= 0
    )
    BEGIN

        THROW 53103,
              'Invalid seed payment amount.',
              1;

    END;


    --------------------------------------------------
    -- 06. EXISTING SEED PROTECTION
    --------------------------------------------------

    DECLARE @ExistingRecords INT;

    SELECT

        @ExistingRecords = COUNT(*)

    FROM dbo.Payments AS P
        WITH (UPDLOCK, HOLDLOCK)

    INNER JOIN @ResolvedPayments AS R

        ON P.PaymentNumber = R.PaymentNumber;


    IF @ExistingRecords > 0
    BEGIN

        IF @ExistingRecords <>
        (
            SELECT COUNT(*)
            FROM @ResolvedPayments
        )
        BEGIN

            THROW 53104,
                  'Partial payment seed detected.',
                  1;

        END;


        IF EXISTS
        (
            SELECT

                PaymentNumber,
                OrderId,
                PaymentMethodId,
                CurrencyCode,
                PaymentAmount

            FROM @ResolvedPayments

            EXCEPT

            SELECT

                P.PaymentNumber,
                P.OrderId,
                P.PaymentMethodId,
                P.CurrencyCode,
                P.PaymentAmount

            FROM dbo.Payments AS P

            INNER JOIN @ResolvedPayments AS R

                ON P.PaymentNumber = R.PaymentNumber
        )
        BEGIN

            THROW 53105,
                  'Existing payment seed data does not match.',
                  1;

        END;

    END

    ELSE
    BEGIN

        --------------------------------------------------
        -- 07. VALIDATE ORDER STATES
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @PaymentSeed AS S

            INNER JOIN dbo.Orders AS O

                ON S.OrderNumber = O.OrderNumber

            WHERE O.OrderStatus <>
                  S.ExpectedOrderStatus
        )
        BEGIN

            THROW 53106,
                  'Unexpected order status for payment seed.',
                  1;

        END;


        --------------------------------------------------
        -- 08. VALIDATE ACTIVE PAYMENT METHODS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @ResolvedPayments AS R

            INNER JOIN dbo.PaymentMethods AS PM

                ON R.PaymentMethodId =
                   PM.PaymentMethodId

            WHERE PM.IsActive = 0
        )
        BEGIN

            THROW 53107,
                  'Inactive payment method detected.',
                  1;

        END;


        --------------------------------------------------
        -- 09. PROTECT EXISTING ORDER PAYMENTS
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Payments AS P
                WITH (UPDLOCK, HOLDLOCK)

            INNER JOIN @ResolvedPayments AS R

                ON P.OrderId = R.OrderId
        )
        BEGIN

            THROW 53108,
                  'Target orders already contain payment records.',
                  1;

        END;


        --------------------------------------------------
        -- 10. INSERT PAYMENT RECORDS
        --------------------------------------------------

        INSERT INTO dbo.Payments
        (
            PaymentNumber,
            OrderId,
            PaymentMethodId,
            PaymentStatus,
            CurrencyCode,
            PaymentAmount,
            AuthorizedAmount,
            CapturedAmount,
            RefundedAmount,
            ProviderName,
            ProviderPaymentId,
            CreatedByUserId,
            Notes,
            CreatedAt
        )
        SELECT

            PaymentNumber,
            OrderId,
            PaymentMethodId,
            'PENDING',
            CurrencyCode,
            PaymentAmount,
            0,
            0,
            0,
            ProviderName,
            ProviderPaymentId,
            CreatedByUserId,
            Notes,
            @Now

        FROM @ResolvedPayments;

        SET @InsertedRecords = @@ROWCOUNT;

    END;


    --------------------------------------------------
    -- 11. VALIDATE SPLIT PAYMENT
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1

        FROM dbo.Orders AS O

        INNER JOIN dbo.Payments AS P

            ON O.OrderId = P.OrderId

        WHERE O.OrderNumber = N'ORD-0008'

          AND P.PaymentNumber IN
          (
              N'PAY-0008',
              N'PAY-0009'
          )

        GROUP BY

            O.OrderId,
            O.TotalAmount

        HAVING SUM(P.PaymentAmount) <>
               O.TotalAmount
    )
    BEGIN

        THROW 53109,
              'Split payment amount does not match order total.',
              1;

    END;


    --------------------------------------------------
    -- 12. COMMIT
    --------------------------------------------------

    COMMIT TRANSACTION;


    --------------------------------------------------
    -- 13. SEED EXECUTION RESULT
    --------------------------------------------------

    SELECT

        @InsertedRecords AS InsertedRecords,

        CASE

            WHEN @InsertedRecords = 0
                THEN 'ALREADY_SEEDED'

            ELSE 'SUCCESS'

        END AS SeedStatus;


    --------------------------------------------------
    -- 14. PAYMENT SEED OVERVIEW
    --------------------------------------------------

    SELECT

        P.PaymentId,

        P.PaymentNumber,

        O.OrderNumber,

        O.OrderStatus,

        PM.PaymentMethodName,

        P.PaymentStatus,

        S.TargetPaymentStatus,

        P.CurrencyCode,

        O.TotalAmount AS OrderTotalAmount,

        P.PaymentAmount,

        P.AuthorizedAmount,

        P.CapturedAmount,

        P.RefundedAmount,

        P.NetPaidAmount,

        P.RemainingCaptureAmount

    FROM dbo.Payments AS P

    INNER JOIN @PaymentSeed AS S

        ON P.PaymentNumber = S.PaymentNumber

    INNER JOIN dbo.Orders AS O

        ON P.OrderId = O.OrderId

    INNER JOIN dbo.PaymentMethods AS PM

        ON P.PaymentMethodId = PM.PaymentMethodId

    ORDER BY P.PaymentNumber;


END TRY

BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

GO