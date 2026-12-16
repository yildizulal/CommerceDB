USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- FAIL PAYMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_FailPayment

    @PaymentId BIGINT,

    @FailedByUserId INT,

    @FailureReason NVARCHAR(500),

    @IdempotencyKey VARCHAR(100),

    @ProviderTransactionId NVARCHAR(150) = NULL,

    @ResponseCode NVARCHAR(50) = NULL,

    @ResponseMessage NVARCHAR(500) = NULL,

    @Notes NVARCHAR(1000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;


    --------------------------------------------------
    -- 01. INPUT VALIDATION
    --------------------------------------------------

    IF @PaymentId IS NULL OR @PaymentId <= 0
    BEGIN

        THROW 54401,
              'Invalid payment identifier.',
              1;

    END;


    IF @FailedByUserId IS NULL
       OR @FailedByUserId <= 0
    BEGIN

        THROW 54402,
              'Invalid user identifier.',
              1;

    END;


    SET @FailureReason =
        NULLIF(TRIM(@FailureReason), N'');


    IF @FailureReason IS NULL
    BEGIN

        THROW 54403,
              'Payment failure reason is required.',
              1;

    END;


    IF @IdempotencyKey IS NULL

       OR LEN(@IdempotencyKey) = 0

       OR DATALENGTH(@IdempotencyKey) <>
          LEN(@IdempotencyKey)

       OR @IdempotencyKey
          COLLATE Latin1_General_100_BIN2
          LIKE '%[^A-Za-z0-9_-]%'
    BEGIN

        THROW 54404,
              'Invalid idempotency key.',
              1;

    END;


    SET @ProviderTransactionId =
        NULLIF(TRIM(@ProviderTransactionId), N'');

    SET @ResponseCode =
        NULLIF(TRIM(@ResponseCode), N'');

    SET @ResponseMessage =
        NULLIF(TRIM(@ResponseMessage), N'');

    SET @Notes =
        NULLIF(TRIM(@Notes), N'');


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;
        DECLARE @OrderCurrencyCode CHAR(3);

        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @PaymentAmount DECIMAL(19,2);

        DECLARE @AuthorizedAmount DECIMAL(19,2);
        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @CurrencyCode CHAR(3);

        DECLARE @PaymentMethodId INT;
        DECLARE @PaymentMethodCode VARCHAR(30);
        DECLARE @IsOnlinePayment BIT;

        DECLARE @ProviderName NVARCHAR(100);
        DECLARE @ProviderPaymentId NVARCHAR(150);

        DECLARE @TransactionType VARCHAR(20);
        DECLARE @TransactionNumber NVARCHAR(50);

        DECLARE @ExistingTransactionId BIGINT;
        DECLARE @PaymentTransactionId BIGINT;

        DECLARE @Now DATETIME2(0);


        --------------------------------------------------
        -- 03. USER AUTHORIZATION
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users AS U

            INNER JOIN dbo.UserRoles AS UR
                ON U.UserId = UR.UserId

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE U.UserId = @FailedByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 54405,
                  'User is not authorized to fail payments.',
                  1;

        END;


        --------------------------------------------------
        -- 04. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT

            @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
        BEGIN

            THROW 54406,
                  'Payment was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 05. LOCK ORDER
        --------------------------------------------------

        SELECT

            @OrderCurrencyCode = CurrencyCode

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderCurrencyCode IS NULL
        BEGIN

            THROW 54407,
                  'Related order was not found.',
                  1;

        END;


        --------------------------------------------------
        -- 06. LOCK PAYMENT
        --------------------------------------------------

        SELECT

            @PaymentStatus = PaymentStatus,

            @PaymentAmount = PaymentAmount,

            @AuthorizedAmount = AuthorizedAmount,

            @CapturedAmount = CapturedAmount,

            @RefundedAmount = RefundedAmount,

            @CurrencyCode = CurrencyCode,

            @PaymentMethodId = PaymentMethodId,

            @ProviderName = ProviderName,

            @ProviderPaymentId = ProviderPaymentId

        FROM dbo.Payments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND OrderId = @OrderId;


        IF @PaymentStatus IS NULL
        BEGIN

            THROW 54408,
                  'Payment relationship is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 07. RESOLVE PAYMENT METHOD
        --------------------------------------------------

        SELECT

            @PaymentMethodCode =
                PaymentMethodCode,

            @IsOnlinePayment =
                IsOnlinePayment

        FROM dbo.PaymentMethods
            WITH (HOLDLOCK)

        WHERE PaymentMethodId = @PaymentMethodId;


        IF @PaymentMethodCode IS NULL
        BEGIN

            THROW 54409,
                  'Payment method was not found.',
                  1;

        END;


        IF @PaymentMethodCode NOT IN
        (
            'CREDIT_CARD',
            'DEBIT_CARD',
            'BANK_TRANSFER',
            'CASH_ON_DELIVERY',
            'DIGITAL_WALLET'
        )
        BEGIN

            THROW 54410,
                  'Unsupported payment method.',
                  1;

        END;


        --------------------------------------------------
        -- 08. DETERMINE TRANSACTION TYPE
        --------------------------------------------------

        SET @TransactionType =

            CASE

                WHEN @PaymentMethodCode = 'CREDIT_CARD'

                    THEN 'AUTHORIZATION'

                ELSE 'SALE'

            END;


        --------------------------------------------------
        -- 09. IDEMPOTENCY CONTROL
        --------------------------------------------------

        SELECT

            @ExistingTransactionId =
                PaymentTransactionId

        FROM dbo.PaymentTransactions
            WITH (UPDLOCK, HOLDLOCK)

        WHERE IdempotencyKey =
              @IdempotencyKey
              COLLATE Latin1_General_100_BIN2;


        IF @ExistingTransactionId IS NOT NULL
        BEGIN

            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions

                WHERE PaymentTransactionId =
                      @ExistingTransactionId

                  AND PaymentId = @PaymentId

                  AND TransactionType = @TransactionType

                  AND TransactionStatus = 'FAILED'

                  AND ParentTransactionId IS NULL

                  AND Amount = @PaymentAmount

                  AND CurrencyCode = @CurrencyCode

                  AND PreviousPaymentStatus = 'PENDING'

                  AND NewPaymentStatus = 'FAILED'

                  AND FailureReason = @FailureReason

                  AND ProcessedByUserId =
                      @FailedByUserId

                  AND
                  (
                      ProviderName = @ProviderName

                      OR
                      (
                          ProviderName IS NULL

                          AND @ProviderName IS NULL
                      )
                  )

                  AND
                  (
                      ProviderTransactionId =
                          @ProviderTransactionId

                      OR
                      (
                          ProviderTransactionId IS NULL

                          AND @ProviderTransactionId IS NULL
                      )
                  )
            )
            BEGIN

                THROW 54411,
                      'Idempotency key belongs to a different request.',
                      1;

            END;


            COMMIT TRANSACTION;


            SELECT

                PT.PaymentTransactionId,

                PT.TransactionNumber,

                PT.PaymentId,

                PT.TransactionType,

                PT.TransactionStatus,

                PT.Amount AS FailedAmount,

                PT.CurrencyCode,

                PT.FailureReason,

                PT.NewPaymentStatus
                    AS ResultingPaymentStatus,

                PT.ProcessedAt,

                'ALREADY_PROCESSED'
                    AS OperationResult

            FROM dbo.PaymentTransactions AS PT

            WHERE PT.PaymentTransactionId =
                  @ExistingTransactionId;


            RETURN;

        END;


        --------------------------------------------------
        -- 10. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus <> 'PENDING'
        BEGIN

            THROW 54412,
                  'Only pending payments can be marked as failed.',
                  1;

        END;


        --------------------------------------------------
        -- 11. VALIDATE FINANCIAL STATE
        --------------------------------------------------

        IF @AuthorizedAmount <> 0

           OR @CapturedAmount <> 0

           OR @RefundedAmount <> 0
        BEGIN

            THROW 54413,
                  'Payment contains financial activity.',
                  1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE CURRENCY
        --------------------------------------------------

        IF @CurrencyCode <> @OrderCurrencyCode
        BEGIN

            THROW 54414,
                  'Payment currency does not match order currency.',
                  1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE PROVIDER INFORMATION
        --------------------------------------------------

        IF @IsOnlinePayment = 0

           AND
           (
               @ProviderName IS NOT NULL

               OR @ProviderPaymentId IS NOT NULL

               OR @ProviderTransactionId IS NOT NULL
           )
        BEGIN

            THROW 54415,
                  'Offline payments cannot contain provider references.',
                  1;

        END;


        IF @ProviderTransactionId IS NOT NULL

           AND @ProviderName IS NULL
        BEGIN

            THROW 54416,
                  'Provider name is required.',
                  1;

        END;


        IF @ProviderTransactionId IS NOT NULL

           AND EXISTS
           (
               SELECT 1

               FROM dbo.PaymentTransactions
                   WITH (UPDLOCK, HOLDLOCK)

               WHERE ProviderName = @ProviderName

                 AND ProviderTransactionId =
                     @ProviderTransactionId
           )
        BEGIN

            THROW 54417,
                  'Provider transaction reference already exists.',
                  1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE TRANSACTION HISTORY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND TransactionStatus IN
              (
                  'PENDING',
                  'PROCESSING',
                  'SUCCESS'
              )
        )
        BEGIN

            THROW 54418,
                  'Payment contains an active or successful transaction.',
                  1;

        END;


        --------------------------------------------------
        -- 15. GENERATE TRANSACTION NUMBER
        --------------------------------------------------

        SET @Now = SYSUTCDATETIME();


        SET @TransactionNumber =

            CONCAT
            (
                N'TXN-',

                CONVERT(CHAR(8), @Now, 112),

                N'-',

                REPLACE
                (
                    CONVERT(VARCHAR(36), NEWID()),
                    '-',
                    ''
                )
            );


        --------------------------------------------------
        -- 16. INSERT FAILED TRANSACTION
        --------------------------------------------------

        INSERT INTO dbo.PaymentTransactions
        (
            TransactionNumber,
            PaymentId,
            ParentTransactionId,
            TransactionType,
            TransactionStatus,
            CurrencyCode,
            Amount,
            ProviderName,
            ProviderTransactionId,
            IdempotencyKey,
            ResponseCode,
            ResponseMessage,
            FailureReason,
            PreviousPaymentStatus,
            NewPaymentStatus,
            ProcessedByUserId,
            Notes,
            ProcessedAt,
            CreatedAt
        )
        VALUES
        (
            @TransactionNumber,
            @PaymentId,
            NULL,
            @TransactionType,
            'FAILED',
            @CurrencyCode,
            @PaymentAmount,
            @ProviderName,
            @ProviderTransactionId,
            @IdempotencyKey,

            ISNULL(@ResponseCode, N'FAILED'),

            ISNULL
            (
                @ResponseMessage,
                N'Payment attempt failed.'
            ),

            @FailureReason,
            'PENDING',
            'FAILED',
            @FailedByUserId,
            @Notes,
            @Now,
            @Now
        );


        SET @PaymentTransactionId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 17. UPDATE PAYMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Payments

        SET

            PaymentStatus = 'FAILED',

            FailureReason = @FailureReason,

            FailedAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentId = @PaymentId;


        --------------------------------------------------
        -- 18. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 19. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @PaymentTransactionId
                AS PaymentTransactionId,

            @TransactionNumber
                AS TransactionNumber,

            @PaymentId
                AS PaymentId,

            @TransactionType
                AS TransactionType,

            'FAILED'
                AS TransactionStatus,

            @PaymentAmount
                AS FailedAmount,

            @CurrencyCode
                AS CurrencyCode,

            @FailureReason
                AS FailureReason,

            'FAILED'
                AS ResultingPaymentStatus,

            @Now
                AS ProcessedAt,

            'SUCCESS'
                AS OperationResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO