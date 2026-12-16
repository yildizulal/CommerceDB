USE CommerceDB;
GO

SET ANSI_NULLS ON;
GO

SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------
-- REFUND MANAGEMENT
-- REJECT REFUND PROCEDURE
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.usp_RejectRefund

    @RefundId BIGINT,

    @RejectedByUserId INT,

    @RejectionReason NVARCHAR(500)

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
        THROW 55101, 'Invalid refund identifier.', 1;

    IF @RejectedByUserId IS NULL
       OR @RejectedByUserId <= 0
        THROW 55102, 'Invalid user identifier.', 1;

    SET @RejectionReason =
        NULLIF(TRIM(@RejectionReason), N'');

    IF @RejectionReason IS NULL
        THROW 55103, 'Refund rejection reason is required.', 1;


    BEGIN TRY

        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 02. DECLARE VARIABLES
        --------------------------------------------------

        DECLARE @OrderId BIGINT;
        DECLARE @OrderCurrencyCode CHAR(3);

        DECLARE @PaymentId BIGINT;
        DECLARE @PaymentStatus VARCHAR(25);
        DECLARE @PaymentCurrencyCode CHAR(3);

        DECLARE @CapturedAmount DECIMAL(19,2);
        DECLARE @RefundedAmount DECIMAL(19,2);

        DECLARE @RefundNumber NVARCHAR(50);
        DECLARE @RefundStatus VARCHAR(20);
        DECLARE @RefundAmount DECIMAL(19,2);
        DECLARE @RefundCurrencyCode CHAR(3);

        DECLARE @RefundTransactionId BIGINT;

        DECLARE @ExistingRejectedByUserId INT;
        DECLARE @ExistingRejectionReason NVARCHAR(500);

        DECLARE @LedgerCapturedAmount DECIMAL(28,2);
        DECLARE @LedgerRefundedAmount DECIMAL(28,2);

        DECLARE @CompletedRefundAmount DECIMAL(28,2);
        DECLARE @ActiveRefundAmount DECIMAL(28,2);

        DECLARE @RemainingRefundBalance DECIMAL(28,2);

        DECLARE @OperationResult VARCHAR(20) = 'SUCCESS';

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

            WHERE U.UserId = @RejectedByUserId
              AND U.IsActive = 1

              AND R.RoleName IN
              (
                  'Admin',
                  'SalesManager'
              )
        )
            THROW 55104,
                  'User is not authorized to reject refunds.',
                  1;


        --------------------------------------------------
        -- 04. RESOLVE PAYMENT IDENTIFIER
        --------------------------------------------------

        SELECT @PaymentId = PaymentId

        FROM dbo.Refunds

        WHERE RefundId = @RefundId;


        IF @PaymentId IS NULL
            THROW 55105, 'Refund request was not found.', 1;


        --------------------------------------------------
        -- 05. RESOLVE ORDER IDENTIFIER
        --------------------------------------------------

        SELECT @OrderId = OrderId

        FROM dbo.Payments

        WHERE PaymentId = @PaymentId;


        IF @OrderId IS NULL
            THROW 55106, 'Related payment was not found.', 1;


        --------------------------------------------------
        -- 06. LOCK ORDER
        --------------------------------------------------

        SELECT

            @OrderCurrencyCode = CurrencyCode

        FROM dbo.Orders
            WITH (UPDLOCK, HOLDLOCK)

        WHERE OrderId = @OrderId;


        IF @OrderCurrencyCode IS NULL
            THROW 55107, 'Related order was not found.', 1;


        --------------------------------------------------
        -- 07. LOCK PAYMENT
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
            THROW 55108, 'Payment relationship is invalid.', 1;


        --------------------------------------------------
        -- 08. LOCK REFUND REQUEST
        --------------------------------------------------

        SELECT

            @RefundNumber = RefundNumber,

            @RefundStatus = RefundStatus,

            @RefundAmount = RefundAmount,

            @RefundCurrencyCode = CurrencyCode,

            @RefundTransactionId = RefundTransactionId,

            @ExistingRejectedByUserId = RejectedByUserId,

            @ExistingRejectionReason = RejectionReason

        FROM dbo.Refunds
            WITH (UPDLOCK, HOLDLOCK)

        WHERE RefundId = @RefundId

          AND PaymentId = @PaymentId;


        IF @RefundStatus IS NULL
            THROW 55109, 'Refund relationship is invalid.', 1;


        --------------------------------------------------
        -- 09. VALIDATE TRANSACTION RELATIONSHIP
        --------------------------------------------------

        IF @RefundTransactionId IS NOT NULL
            THROW 55110,
                  'Refund already contains a financial transaction.',
                  1;


        --------------------------------------------------
        -- 10. DUPLICATE REJECTION PROTECTION
        --------------------------------------------------

        IF @RefundStatus = 'REJECTED'
        BEGIN

            IF @ExistingRejectedByUserId IS NULL

               OR @ExistingRejectedByUserId <>
                  @RejectedByUserId

               OR @ExistingRejectionReason IS NULL

               OR @ExistingRejectionReason <>
                  @RejectionReason

                THROW 55111,
                      'Existing rejection request does not match.',
                      1;


            SET @OperationResult = 'ALREADY_PROCESSED';

        END

        ELSE
        BEGIN

            --------------------------------------------------
            -- 11. VALIDATE REFUND STATUS
            --------------------------------------------------

            IF @RefundStatus <> 'PENDING'
                THROW 55112,
                      'Only pending refunds can be rejected.',
                      1;


            --------------------------------------------------
            -- 12. VALIDATE CURRENCIES
            --------------------------------------------------

            IF @RefundCurrencyCode <> @PaymentCurrencyCode

               OR @PaymentCurrencyCode <> @OrderCurrencyCode

                THROW 55113,
                      'Refund currency mismatch detected.',
                      1;


            --------------------------------------------------
            -- 13. VALIDATE RELATED CURRENCIES
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.PaymentTransactions
                    WITH (UPDLOCK, HOLDLOCK)

                WHERE PaymentId = @PaymentId

                  AND CurrencyCode <> @PaymentCurrencyCode
            )
                THROW 55114,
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
                THROW 55115,
                      'Refund currency mismatch detected.',
                      1;


            --------------------------------------------------
            -- 14. FINANCIAL LEDGER RECONCILIATION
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

                THROW 55116,
                      'Payment financial reconciliation failed.',
                      1;


            --------------------------------------------------
            -- 15. VALIDATE COMPLETED REFUNDS
            --------------------------------------------------

            SELECT

                @CompletedRefundAmount =
                    ISNULL(SUM(RefundAmount), 0)

            FROM dbo.Refunds
                WITH (UPDLOCK, HOLDLOCK)

            WHERE PaymentId = @PaymentId

              AND RefundStatus = 'COMPLETED';


            IF @CompletedRefundAmount <> @RefundedAmount

                THROW 55117,
                      'Completed refund reconciliation failed.',
                      1;


            --------------------------------------------------
            -- 16. REJECT REFUND REQUEST
            --------------------------------------------------

            SET @Now = SYSUTCDATETIME();


            UPDATE dbo.Refunds

            SET

                RefundStatus = 'REJECTED',

                RejectedByUserId = @RejectedByUserId,

                RejectionReason = @RejectionReason,

                RejectedAt = @Now,

                UpdatedAt = @Now

            WHERE RefundId = @RefundId

              AND RefundStatus = 'PENDING';


            IF @@ROWCOUNT <> 1

                THROW 55118,
                      'Refund rejection update failed.',
                      1;

        END;


        --------------------------------------------------
        -- 17. RECALCULATE ACTIVE REFUND COMMITMENTS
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
        -- 18. PREPARE OPERATION RESULT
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

            RF.RejectedByUserId,

            RF.RejectionReason,

            @PaymentStatus AS PaymentStatus,

            @CapturedAmount AS CapturedAmount,

            @RefundedAmount AS RefundedAmount,

            @CapturedAmount - @RefundedAmount
                AS NetPaidAmount,

            @ActiveRefundAmount
                AS ActiveRefundAmount,

            @RemainingRefundBalance
                AS RemainingRefundBalance,

            RF.RejectedAt,

            @OperationResult AS OperationResult

        INTO #RejectRefundResult

        FROM dbo.Refunds AS RF

        WHERE RF.RefundId = @RefundId;


        --------------------------------------------------
        -- 19. COMMIT TRANSACTION
        --------------------------------------------------

        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 20. RETURN OPERATION RESULT
        --------------------------------------------------

        SELECT *

        FROM #RejectRefundResult;


        DROP TABLE #RejectRefundResult;


    END TRY

    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;

GO