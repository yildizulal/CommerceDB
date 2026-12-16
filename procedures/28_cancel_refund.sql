USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- REFUND MANAGEMENT
-- CANCEL REFUND PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_CancelRefund

    @RefundId BIGINT,

    @CancelledByUserId INT,

    @CancellationReason NVARCHAR(500)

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

    IF @RefundId IS NULL OR @RefundId <= 0
        THROW 55201, 'Invalid refund identifier.', 1;

    IF @CancelledByUserId IS NULL
       OR @CancelledByUserId <= 0
        THROW 55202, 'Invalid user identifier.', 1;

    SET @CancellationReason =
        NULLIF(TRIM(@CancellationReason), N'');

    IF @CancellationReason IS NULL
        THROW 55203, 'Refund cancellation reason is required.', 1;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;
        DECLARE @CustomerId INT;
        DECLARE @CustomerUserId INT;
        DECLARE @OrderCurrencyCode CHAR(3);

        DECLARE @PaymentId BIGINT;
        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @PaymentCurrencyCode CHAR(3);

        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @RefundStatus VARCHAR(20);
        DECLARE @RefundCurrencyCode CHAR(3);
        DECLARE @RefundTransactionId BIGINT;

        DECLARE @ExistingCancelledByUserId INT;
        DECLARE @ExistingCancellationReason NVARCHAR(500);

        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);
        DECLARE @CompletedRefundAmount DECIMAL(28,2);

        DECLARE @ActiveRefundAmount DECIMAL(28,2);
        DECLARE @RemainingRefundBalance DECIMAL(28,2);

        DECLARE @IsAdmin BIT = 0;
        DECLARE @IsSalesManager BIT = 0;
        DECLARE @IsOrderOwner BIT = 0;

        DECLARE @OperationResult VARCHAR(20) = 'SUCCESS';

        DECLARE @Now DATETIME2(0);


        --------------------------------------------------
        -- 03. VALIDATE ACTIVE USER
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.Users

            WHERE UserId = @CancelledByUserId
              AND IsActive = 1
        )
            THROW 55204,
                  'User was not found or is inactive.',
                  1;


        --------------------------------------------------
        -- 04. RESOLVE PAYMENT IDENTIFIER
        --------------------------------------------------

        SELECT @PaymentId = PaymentId

        FROM dbo.Refunds

        WHERE RefundId = @RefundId;


        IF @PaymentId IS NULL
            THROW 55205, 'Refund request was not found.', 1;


        --------------------------------------------------
        -- 05. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
            THROW 55206, 'Related payment was not found.', 1;


        --------------------------------------------------
        -- 06. LOCK ORDER
        --------------------------------------------------

        SELECT

            @CustomerId = CustomerId,

            @OrderCurrencyCode = CurrencyCode

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @CustomerId IS NULL
            THROW 55207, 'Related order was not found.', 1;


        --------------------------------------------------
        -- 07. RESOLVE ORDER OWNER
        --------------------------------------------------

        SELECT @CustomerUserId = UserId

        FROM dbo.Customers

        WHERE CustomerId = @CustomerId;


        IF @CustomerUserId = @CancelledByUserId
            SET @IsOrderOwner = 1;


        --------------------------------------------------
        -- 08. ROLE AUTHORIZATION
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CancelledByUserId

              AND R.RoleName = 'Admin'
        )
            SET @IsAdmin = 1;


        IF EXISTS
        (
            SELECT 1

            FROM dbo.UserRoles AS UR

            INNER JOIN dbo.Roles AS R
                ON UR.RoleId = R.RoleId

            WHERE UR.UserId = @CancelledByUserId

              AND R.RoleName = 'SalesManager'
        )
            SET @IsSalesManager = 1;


        IF @IsAdmin = 0

           AND @IsSalesManager = 0

           AND @IsOrderOwner = 0

            THROW 55208,
                  'User is not authorized to cancel this refund.',
                  1;


        --------------------------------------------------
        -- 09. LOCK PAYMENT
        --------------------------------------------------

        SELECT

            @PaymentStatus = PaymentStatus,

            @PaymentCurrencyCode = CurrencyCode,

            @CapturedAmount = CapturedAmount,

            @RefundedAmount = RefundedAmount

        FROM dbo.Payments
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND OrderId = @OrderId;


        IF @PaymentStatus IS NULL
            THROW 55209, 'Payment relationship is invalid.', 1;


        --------------------------------------------------
        -- 10. LOCK REFUND REQUEST
        --------------------------------------------------

        SELECT

            @RefundStatus = RefundStatus,

            @RefundCurrencyCode = CurrencyCode,

            @RefundTransactionId = RefundTransactionId,

            @ExistingCancelledByUserId =
                CancelledByUserId,

            @ExistingCancellationReason =
                CancellationReason

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE RefundId = @RefundId

          AND PaymentId = @PaymentId;


        IF @RefundStatus IS NULL
            THROW 55210, 'Refund relationship is invalid.', 1;


        --------------------------------------------------
        -- 11. VALIDATE TRANSACTION RELATIONSHIP
        --------------------------------------------------

        IF @RefundTransactionId IS NOT NULL
            THROW 55211,
                  'Refund already contains a financial transaction.',
                  1;


        --------------------------------------------------
        -- 12. DUPLICATE CANCELLATION PROTECTION
        --------------------------------------------------

        IF @RefundStatus = 'CANCELLED'
        BEGIN

            IF @ExistingCancelledByUserId IS NULL

               OR @ExistingCancelledByUserId <>
                  @CancelledByUserId

               OR @ExistingCancellationReason IS NULL

               OR @ExistingCancellationReason <>
                  @CancellationReason

                THROW 55212,
                      'Existing cancellation request does not match.',
                      1;


            SET @OperationResult = 'ALREADY_PROCESSED';

        END

        ELSE
        BEGIN

            --------------------------------------------------
            -- 13. VALIDATE REFUND STATUS
            --------------------------------------------------

            IF @RefundStatus NOT IN
            (
                'PENDING',
                'APPROVED'
            )
                THROW 55213,
                      'Only pending or approved refunds can be cancelled.',
                      1;


            --------------------------------------------------
            -- 14. VALIDATE CURRENCIES
            --------------------------------------------------

            IF @RefundCurrencyCode <> @PaymentCurrencyCode

               OR @PaymentCurrencyCode <> @OrderCurrencyCode

                THROW 55214,
                      'Refund currency mismatch detected.',
                      1;


            --------------------------------------------------
            -- 15. VALIDATE RELATED CURRENCIES
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE PaymentId = @PaymentId

                  AND CurrencyCode <> @PaymentCurrencyCode
            )
                THROW 55215,
                      'Payment transaction currency mismatch detected.',
                      1;


            IF EXISTS
            (
                SELECT 1

                FROM dbo.Refunds
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE PaymentId = @PaymentId

                  AND CurrencyCode <> @PaymentCurrencyCode
            )
                THROW 55216,
                      'Refund currency mismatch detected.',
                      1;


            --------------------------------------------------
            -- 16. FINANCIAL LEDGER RECONCILIATION
            --------------------------------------------------

            SELECT

                @LedgerCapturedAmount =
                    ISNULL
                    (
                        SUM
                        (
                            CASE

                                WHEN TransactionType IN
                                (
                                    'CAPTURE',
                                    'SALE'
                                )

                                AND TransactionStatus = 'SUCCESS'

                                    THEN Amount

                                ELSE 0

                            END
                        ),
                        0
                    ),

                @LedgerRefundedAmount =
                    ISNULL
                    (
                        SUM
                        (
                            CASE

                                WHEN TransactionType = 'REFUND'

                                 AND TransactionStatus = 'SUCCESS'

                                    THEN Amount

                                ELSE 0

                            END
                        ),
                        0
                    )

            FROM dbo.PaymentTransactions
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId;


            IF @LedgerCapturedAmount <> @CapturedAmount

               OR @LedgerRefundedAmount <> @RefundedAmount

                THROW 55217,
                      'Payment financial reconciliation failed.',
                      1;


            --------------------------------------------------
            -- 17. VALIDATE COMPLETED REFUNDS
            --------------------------------------------------

            SELECT

                @CompletedRefundAmount =
                    ISNULL(SUM(RefundAmount), 0)

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND RefundStatus = 'COMPLETED';


            IF @CompletedRefundAmount <> @RefundedAmount

                THROW 55218,
                      'Completed refund reconciliation failed.',
                      1;


            --------------------------------------------------
            -- 18. CANCEL REFUND REQUEST
            --------------------------------------------------

            SET @Now = SYSUTCDATETIME();


            UPDATE dbo.Refunds

            SET

                RefundStatus = 'CANCELLED',

                CancelledByUserId = @CancelledByUserId,

                CancellationReason = @CancellationReason,

                CancelledAt = @Now,

                UpdatedAt = @Now

            WHERE RefundId = @RefundId

              AND PaymentId = @PaymentId

              AND RefundStatus IN
              (
                  'PENDING',
                  'APPROVED'
              )

              AND RefundTransactionId IS NULL;


            IF @@ROWCOUNT <> 1

                THROW 55219,
                      'Refund cancellation update failed.',
                      1;

        END;


        --------------------------------------------------
        -- 19. RECALCULATE ACTIVE REFUND COMMITMENTS
        --------------------------------------------------

        SELECT

            @ActiveRefundAmount =
                ISNULL(SUM(RefundAmount), 0)

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE PaymentId = @PaymentId

          AND RefundStatus IN
          (
              'PENDING',
              'APPROVED',
              'PROCESSING'
          );


        SET @RemainingRefundBalance =

            CAST(@CapturedAmount AS DECIMAL(28,2))

            - CAST(@RefundedAmount AS DECIMAL(28,2))

            - @ActiveRefundAmount;


        --------------------------------------------------
        -- 20. PREPARE OPERATION RESULT
        --------------------------------------------------

        SELECT

            RF.RefundId,

            RF.RefundNumber,

            @OrderId AS OrderId,

            RF.PaymentId,

            RF.OriginalTransactionId,

            RF.RefundStatus,

            RF.CurrencyCode,

            RF.RefundAmount,

            RF.ApprovedByUserId,

            RF.ApprovedAt,

            RF.CancelledByUserId,

            RF.CancellationReason,

            @PaymentStatus AS PaymentStatus,

            @CapturedAmount AS CapturedAmount,

            @RefundedAmount AS RefundedAmount,

            @CapturedAmount - @RefundedAmount
                AS NetPaidAmount,

            @ActiveRefundAmount
                AS ActiveRefundAmount,

            @RemainingRefundBalance
                AS RemainingRefundBalance,

            RF.CancelledAt,

            @OperationResult AS OperationResult

        INTO #CancelRefundResult

        FROM dbo.Refunds AS RF

        WHERE RF.RefundId = @RefundId;


        --------------------------------------------------
        -- 21. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 22. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT *

        FROM #CancelRefundResult;


        DROP TABLE #CancelRefundResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO