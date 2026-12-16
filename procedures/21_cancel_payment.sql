USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- PAYMENT MANAGEMENT
-- CANCEL PAYMENT PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CancelPayment

    @PaymentId BIGINT,

    @CancelledByUserId INT,

    @CancellationReason NVARCHAR(500),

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

        THROW 54501,
              'Invalid payment identifier.',
              1;

    END;


    IF @CancelledByUserId IS NULL
       OR @CancelledByUserId <= 0
    BEGIN

        THROW 54502,
              'Invalid user identifier.',
              1;

    END;


    SET @CancellationReason =
        NULLIF(TRIM(@CancellationReason), N'');


    IF @CancellationReason IS NULL
    BEGIN

        THROW 54503,
              'Payment cancellation reason is required.',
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

        THROW 54504,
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

        DECLARE @AuthorizationTransactionId BIGINT;
        DECLARE @AuthorizationTransactionCount INT;
        DECLARE @LedgerAuthorizedAmount DECIMAL(38,2);

        DECLARE @TransactionType VARCHAR(20);
        DECLARE @TransactionStatus VARCHAR(20);
        DECLARE @TransactionAmount DECIMAL(19,2);

        DECLARE @TransactionCancellationReason NVARCHAR(500);

        DECLARE @TransactionNumber NVARCHAR(50);
        DECLARE @PaymentTransactionId BIGINT;
        DECLARE @ExistingTransactionId BIGINT;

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

            WHERE U.UserId = @CancelledByUserId

              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
        BEGIN

            THROW 54505,
                  'User is not authorized to cancel payments.',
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

            THROW 54506,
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

            THROW 54507,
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

            THROW 54508,
                  'Payment relationship is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 07. IDEMPOTENCY CONTROL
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

                FROM dbo.PaymentTransactions AS PT

                INNER JOIN dbo.Payments AS P
                    ON PT.PaymentId = P.PaymentId

                WHERE PT.PaymentTransactionId =
                      @ExistingTransactionId

                  AND PT.PaymentId = @PaymentId

                  AND PT.NewPaymentStatus = 'CANCELLED'

                  AND P.PaymentStatus = 'CANCELLED'

                  AND P.CancellationReason =
                      @CancellationReason

                  AND PT.CurrencyCode = @CurrencyCode

                  AND PT.ProcessedByUserId =
                      @CancelledByUserId

                  AND
                  (
                      (
                          PT.TransactionType = 'VOID'

                          AND PT.TransactionStatus = 'SUCCESS'

                          AND PT.PreviousPaymentStatus =
                              'AUTHORIZED'

                          AND PT.ParentTransactionId IS NOT NULL

                          AND PT.Amount = @AuthorizedAmount
                      )

                      OR

                      (
                          PT.TransactionType IN
                          (
                              'AUTHORIZATION',
                              'SALE'
                          )

                          AND PT.TransactionStatus = 'CANCELLED'

                          AND PT.PreviousPaymentStatus =
                              'PENDING'

                          AND PT.ParentTransactionId IS NULL

                          AND PT.Amount = @PaymentAmount

                          AND PT.CancellationReason =
                              @CancellationReason
                      )
                  )

                  AND
                  (
                      PT.ProviderName = @ProviderName

                      OR
                      (
                          PT.ProviderName IS NULL

                          AND @ProviderName IS NULL
                      )
                  )

                  AND
                  (
                      PT.ProviderTransactionId =
                          @ProviderTransactionId

                      OR
                      (
                          PT.ProviderTransactionId IS NULL

                          AND @ProviderTransactionId IS NULL
                      )
                  )
            )
            BEGIN

                THROW 54509,
                      'Idempotency key belongs to a different request.',
                      1;

            END;


            COMMIT TRANSACTION;


            SELECT

                PT.PaymentTransactionId,

                PT.TransactionNumber,

                PT.PaymentId,

                PT.ParentTransactionId,

                PT.TransactionType,

                PT.TransactionStatus,

                PT.Amount AS CancelledAmount,

                PT.CurrencyCode,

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
        -- 08. VALIDATE PAYMENT STATUS
        --------------------------------------------------

        IF @PaymentStatus NOT IN
        (
            'PENDING',
            'AUTHORIZED'
        )
        BEGIN

            THROW 54510,
                  'Payment status does not allow cancellation.',
                  1;

        END;


        --------------------------------------------------
        -- 09. VALIDATE FINANCIAL STATE
        --------------------------------------------------

        IF @CapturedAmount <> 0

           OR @RefundedAmount <> 0
        BEGIN

            THROW 54511,
                  'Captured payments must be refunded.',
                  1;

        END;


        IF
        (
            @PaymentStatus = 'PENDING'

            AND @AuthorizedAmount <> 0
        )

        OR
        (
            @PaymentStatus = 'AUTHORIZED'

            AND @AuthorizedAmount <= 0
        )
        BEGIN

            THROW 54512,
                  'Payment authorization state is invalid.',
                  1;

        END;


        --------------------------------------------------
        -- 10. VALIDATE CURRENCY
        --------------------------------------------------

        IF @CurrencyCode <> @OrderCurrencyCode
        BEGIN

            THROW 54513,
                  'Payment currency does not match order currency.',
                  1;

        END;


        --------------------------------------------------
        -- 11. RESOLVE PAYMENT METHOD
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

            THROW 54514,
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

            THROW 54515,
                  'Unsupported payment method.',
                  1;

        END;


        --------------------------------------------------
        -- 12. VALIDATE PROVIDER INFORMATION
        --------------------------------------------------

        IF @IsOnlinePayment = 0

           AND
           (
               @ProviderName IS NOT NULL

               OR @ProviderPaymentId IS NOT NULL

               OR @ProviderTransactionId IS NOT NULL
           )
        BEGIN

            THROW 54516,
                  'Offline payments cannot contain provider references.',
                  1;

        END;


        IF @ProviderTransactionId IS NOT NULL

           AND @ProviderName IS NULL
        BEGIN

            THROW 54517,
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

            THROW 54518,
                  'Provider transaction reference already exists.',
                  1;

        END;


        --------------------------------------------------
        -- 13. VALIDATE UNFINISHED TRANSACTIONS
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
                  'PROCESSING'
              )
        )
        BEGIN

            THROW 54519,
                  'Payment contains an unfinished transaction.',
                  1;

        END;


        --------------------------------------------------
        -- 14. VALIDATE REFUND HISTORY
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId
        )
        BEGIN

            THROW 54520,
                  'Payment contains refund history.',
                  1;

        END;


        --------------------------------------------------
        -- 15. HANDLE PENDING PAYMENT
        --------------------------------------------------

        IF @PaymentStatus = 'PENDING'
        BEGIN

            IF EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE PaymentId = @PaymentId

                  AND TransactionStatus = 'SUCCESS'
            )
            BEGIN

                THROW 54521,
                      'Pending payment contains successful transactions.',
                      1;

            END;


            SET @TransactionType =

                CASE

                    WHEN @PaymentMethodCode = 'CREDIT_CARD'

                        THEN 'AUTHORIZATION'

                    ELSE 'SALE'

                END;


            SET @TransactionStatus = 'CANCELLED';

            SET @TransactionAmount = @PaymentAmount;

            SET @AuthorizationTransactionId = NULL;

            SET @TransactionCancellationReason =
                @CancellationReason;

        END;


        --------------------------------------------------
        -- 16. HANDLE AUTHORIZED PAYMENT
        --------------------------------------------------

        ELSE
        BEGIN

            IF @PaymentMethodCode <> 'CREDIT_CARD'

               OR @IsOnlinePayment <> 1
            BEGIN

                THROW 54522,
                      'Payment method does not support authorization void.',
                      1;

            END;


            IF @ProviderName IS NULL

               OR @ProviderPaymentId IS NULL

               OR @ProviderTransactionId IS NULL
            BEGIN

                THROW 54523,
                      'Authorization void requires provider references.',
                      1;

            END;


            --------------------------------------------------
            -- VALIDATE SUCCESSFUL AUTHORIZATION
            --------------------------------------------------

            SELECT

                @AuthorizationTransactionId =
                    MAX(PaymentTransactionId),

                @AuthorizationTransactionCount =
                    COUNT(*),

                @LedgerAuthorizedAmount =
                    ISNULL(SUM(Amount), 0)

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND TransactionType = 'AUTHORIZATION'

              AND TransactionStatus = 'SUCCESS'

              AND CurrencyCode = @CurrencyCode

              AND ProviderName = @ProviderName;


            IF @AuthorizationTransactionCount <> 1

               OR @LedgerAuthorizedAmount <>
                  @AuthorizedAmount
            BEGIN

                THROW 54524,
                      'Authorization reconciliation failed.',
                      1;

            END;


            --------------------------------------------------
            -- VALIDATE REMAINING SUCCESSFUL TRANSACTIONS
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE PaymentId = @PaymentId

                  AND TransactionStatus = 'SUCCESS'

                  AND PaymentTransactionId <>
                      @AuthorizationTransactionId
            )
            BEGIN

                THROW 54525,
                      'Payment contains incompatible financial transactions.',
                      1;

            END;


            SET @TransactionType = 'VOID';

            SET @TransactionStatus = 'SUCCESS';

            SET @TransactionAmount = @AuthorizedAmount;

            SET @TransactionCancellationReason = NULL;

        END;


        --------------------------------------------------
        -- 17. GENERATE TRANSACTION NUMBER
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
        -- 18. INSERT CANCELLATION TRANSACTION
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
            CancellationReason,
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
            @AuthorizationTransactionId,
            @TransactionType,
            @TransactionStatus,
            @CurrencyCode,
            @TransactionAmount,
            @ProviderName,
            @ProviderTransactionId,
            @IdempotencyKey,

            ISNULL
            (
                @ResponseCode,

                CASE

                    WHEN @TransactionType = 'VOID'

                        THEN N'00'

                    ELSE N'CANCELLED'

                END
            ),

            ISNULL
            (
                @ResponseMessage,

                CASE

                    WHEN @TransactionType = 'VOID'

                        THEN N'Authorization successfully voided.'

                    ELSE N'Pending payment cancelled.'

                END
            ),

            @TransactionCancellationReason,
            @PaymentStatus,
            'CANCELLED',
            @CancelledByUserId,
            @Notes,
            @Now,
            @Now
        );


        SET @PaymentTransactionId =
            CAST(SCOPE_IDENTITY() AS BIGINT);


        --------------------------------------------------
        -- 19. UPDATE PAYMENT STATUS
        --------------------------------------------------

        UPDATE dbo.Payments

        SET

            PaymentStatus = 'CANCELLED',

            CancellationReason = @CancellationReason,

            CancelledAt = @Now,

            UpdatedAt = @Now

        WHERE PaymentId = @PaymentId;


        --------------------------------------------------
        -- 20. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 21. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT

            @PaymentTransactionId
                AS PaymentTransactionId,

            @TransactionNumber
                AS TransactionNumber,

            @PaymentId
                AS PaymentId,

            @AuthorizationTransactionId
                AS ParentTransactionId,

            @TransactionType
                AS TransactionType,

            @TransactionStatus
                AS TransactionStatus,

            @TransactionAmount
                AS CancelledAmount,

            @CurrencyCode
                AS CurrencyCode,

            'CANCELLED'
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