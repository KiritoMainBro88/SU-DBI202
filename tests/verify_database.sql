/* Executable regression harness for the reviewed CosplayRentalDB release. */

USE CosplayRentalDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE TABLE #Results
(
    TestID INT IDENTITY(1,1) PRIMARY KEY,
    TestName NVARCHAR(160) NOT NULL,
    Passed BIT NOT NULL,
    Detail NVARCHAR(400) NULL
);

/* Catalog and seed-data checks. */
INSERT #Results(TestName, Passed, Detail)
SELECT N'Catalog contains 11 application tables',
       IIF((SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0) = 11, 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Catalog contains 4 scalar functions',
       IIF((SELECT COUNT(*) FROM sys.objects WHERE type = 'FN' AND is_ms_shipped = 0) = 4, 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Catalog contains 5 stored procedures',
       IIF((SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped = 0) = 5, 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Catalog contains 6 DML triggers',
       IIF((SELECT COUNT(*) FROM sys.triggers WHERE parent_class = 1 AND is_ms_shipped = 0) = 6, 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Catalog contains 4 reporting views',
       IIF((SELECT COUNT(*) FROM sys.views WHERE is_ms_shipped = 0) = 4, 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'LineTotal is a persisted computed column',
       IIF(EXISTS (
           SELECT 1 FROM sys.computed_columns
           WHERE object_id = OBJECT_ID(N'dbo.RentalOrderDetails')
             AND name = N'LineTotal' AND is_persisted = 1
       ), 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'All 12 foreign keys are present',
       IIF((SELECT COUNT(*) FROM sys.foreign_keys WHERE is_ms_shipped = 0) = 12, 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Redundant non-unique Users.Email index was removed',
       IIF(NOT EXISTS (
           SELECT 1 FROM sys.indexes
           WHERE object_id = OBJECT_ID(N'dbo.Users') AND name = N'IX_Users_Email'
       ), 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Seed row counts match the documented fixture',
       IIF(
           (SELECT COUNT(*) FROM dbo.Users) = 7
           AND (SELECT COUNT(*) FROM dbo.Customers) = 3
           AND (SELECT COUNT(*) FROM dbo.Staff) = 3
           AND (SELECT COUNT(*) FROM dbo.Categories) = 4
           AND (SELECT COUNT(*) FROM dbo.PricingPolicies) = 4
           AND (SELECT COUNT(*) FROM dbo.Costumes) = 5
           AND (SELECT COUNT(*) FROM dbo.CostumeVariants) = 7
           AND (SELECT COUNT(*) FROM dbo.RentalOrders) = 5
           AND (SELECT COUNT(*) FROM dbo.RentalOrderDetails) = 5
           AND (SELECT COUNT(*) FROM dbo.Payments) = 6
           AND (SELECT COUNT(*) FROM dbo.MaintenanceRecords) = 3,
           1, 0
       ), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Seed includes a separate late-fee payment',
       IIF(EXISTS (
           SELECT 1 FROM dbo.Payments
           WHERE OrderID = 2 AND PaymentType = 'LateFee' AND Amount = 50000 AND PaymentStatus = 'Paid'
       ), 1, 0), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Customer and staff profiles match their Users.Role values',
       IIF(
           NOT EXISTS (SELECT 1 FROM dbo.Customers c JOIN dbo.Users u ON u.UserID = c.UserID WHERE u.Role <> 'Customer')
           AND NOT EXISTS (SELECT 1 FROM dbo.Staff s JOIN dbo.Users u ON u.UserID = s.UserID WHERE u.Role <> 'Staff'),
           1, 0
       ), NULL;

INSERT #Results(TestName, Passed, Detail)
SELECT N'Seed availability states match active rental and maintenance states',
       IIF(
           (SELECT AvailabilityStatus FROM dbo.CostumeVariants WHERE VariantID = 2) = 'Rented'
           AND (SELECT AvailabilityStatus FROM dbo.CostumeVariants WHERE VariantID = 5) = 'Maintenance'
           AND (SELECT AvailabilityStatus FROM dbo.CostumeVariants WHERE VariantID = 7) = 'Reserved',
           1, 0
       ), NULL;

/* Function contracts and boundary behavior. */
INSERT #Results(TestName, Passed, Detail)
VALUES
(N'Rental total function calculates a valid line', IIF(dbo.fn_CalculateRentalLineTotal('2026-05-20','2026-05-24',120000,300000) = 780000, 1, 0), NULL),
(N'Rental total function rejects an invalid date range', IIF(dbo.fn_CalculateRentalLineTotal('2026-05-24','2026-05-20',120000,300000) = 0, 1, 0), NULL),
(N'Rental total function rejects a negative rate', IIF(dbo.fn_CalculateRentalLineTotal('2026-05-20','2026-05-24',-1,300000) = 0, 1, 0), NULL),
(N'Late-fee function calculates overdue days', IIF(dbo.fn_CalculateLateFee('2026-05-15','2026-05-16',50000) = 50000, 1, 0), NULL),
(N'Late-fee function rejects a negative fee rate', IIF(dbo.fn_CalculateLateFee('2026-05-15','2026-05-16',-50000) = 0, 1, 0), NULL),
(N'Availability function rejects a missing variant', IIF(dbo.fn_CheckVariantAvailable(999999,'2026-08-01','2026-08-03') = 0, 1, 0), NULL),
(N'Availability function rejects an invalid date range', IIF(dbo.fn_CheckVariantAvailable(4,'2026-08-03','2026-08-01') = 0, 1, 0), NULL),
(N'Availability function accepts a free future interval', IIF(dbo.fn_CheckVariantAvailable(4,'2026-08-01','2026-08-03') = 1, 1, 0), NULL),
(N'Active-rental count matches the seed fixture', IIF(dbo.fn_GetCustomerActiveRentalCount(1) = 1, 1, 0), NULL);

/* Expected constraint and trigger rejections. */
DECLARE @Rejected BIT;

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.Payments(OrderID, Amount, PaymentMethod, PaymentStatus, PaymentType)
    VALUES(1, -1, 'Cash', 'Pending', 'Rental');
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Negative payment amount is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.RentalOrders(CustomerID, OrderDate, Status, ExpectedReturnDate, ActualReturnDate)
    VALUES(1, '2026-08-01', 'Returned', '2026-08-03', NULL);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Returned order without ActualReturnDate is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.RentalOrderDetails
        (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
    VALUES(5, 1, '2026-06-06', '2026-06-07', 120000, 300000, 50000);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Duplicate variant inside one order is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.MaintenanceRecords(VariantID, StaffID, StartDate, EndDate, IssueDescription, Status)
    VALUES(4, 1, '2026-08-01', '2026-08-02', N'Invalid open state', 'InProgress');
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Open maintenance record with EndDate is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.Customers(UserID, Address, ActiveRentalLimit) VALUES(1, N'Invalid admin profile', 1);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Customer profile with non-customer role is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.Staff(UserID, Position) VALUES(2, N'Invalid staff profile');
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Staff profile with non-staff role is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    UPDATE dbo.Users SET Role = 'Admin' WHERE UserID = 2;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'User role update conflicting with subtype is rejected', @Rejected, NULL);

/* Cancelled rows may overlap because they do not reserve inventory. */
DECLARE @CancelledOverlapAllowed BIT = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @CancelledOrderID INT;
    INSERT dbo.RentalOrders(CustomerID, StaffID, OrderDate, Status, ExpectedReturnDate)
    VALUES(2, 1, '2026-05-20', 'Cancelled', '2026-05-23');
    SET @CancelledOrderID = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.RentalOrderDetails
        (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
    VALUES(@CancelledOrderID, 2, '2026-05-21', '2026-05-23', 120000, 300000, 50000);
    SET @CancelledOverlapAllowed = 1;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT #Results VALUES(N'Cancelled order detail may overlap an active order', @CancelledOverlapAllowed, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @ActiveOverlapOrderID INT;
    INSERT dbo.RentalOrders(CustomerID, StaffID, OrderDate, Status, ExpectedReturnDate)
    VALUES(2, 1, '2026-05-20', 'Reserved', '2026-05-23');
    SET @ActiveOverlapOrderID = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.RentalOrderDetails
        (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
    VALUES(@ActiveOverlapOrderID, 2, '2026-05-21', '2026-05-23', 120000, 300000, 50000);
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Overlapping active rental detail is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @ReactivateOrderID INT;
    INSERT dbo.RentalOrders(CustomerID, StaffID, OrderDate, Status, ExpectedReturnDate)
    VALUES(2, 1, '2026-05-20', 'Cancelled', '2026-05-23');
    SET @ReactivateOrderID = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.RentalOrderDetails
        (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
    VALUES(@ReactivateOrderID, 2, '2026-05-21', '2026-05-23', 120000, 300000, 50000);
    UPDATE dbo.RentalOrders SET Status = 'Reserved' WHERE OrderID = @ReactivateOrderID;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Reactivating a cancelled overlapping order is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @LimitTestOrderID INT;
    DECLARE @LimitTestStart DATE = DATEADD(DAY, 30, CONVERT(DATE, SYSDATETIME()));
    INSERT dbo.RentalOrders(CustomerID, StaffID, OrderDate, Status, ExpectedReturnDate)
    VALUES(3, 1, CONVERT(DATE, SYSDATETIME()), 'Cancelled', DATEADD(DAY, 2, @LimitTestStart));
    SET @LimitTestOrderID = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.RentalOrderDetails
        (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
    VALUES(@LimitTestOrderID, 4, @LimitTestStart, DATEADD(DAY, 2, @LimitTestStart), 250000, 600000, 100000);
    UPDATE dbo.RentalOrders SET Status = 'Reserved' WHERE OrderID = @LimitTestOrderID;
    UPDATE dbo.Customers SET ActiveRentalLimit = 1 WHERE CustomerID = 3;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Active-rental limit cannot be reduced below current usage', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.MaintenanceRecords(VariantID, StaffID, StartDate, IssueDescription, Status)
    VALUES(4, 1, '2026-08-01', N'First open maintenance', 'InProgress');
    INSERT dbo.MaintenanceRecords(VariantID, StaffID, StartDate, IssueDescription, Status)
    VALUES(4, 1, '2026-08-02', N'Second open maintenance', 'InProgress');
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Second open maintenance record for one variant is rejected', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.MaintenanceRecords(VariantID, StaffID, StartDate, IssueDescription, Status)
    VALUES(2, 1, '2026-08-01', N'Conflicts with active rental', 'InProgress');
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Maintenance conflicting with an active rental is rejected', @Rejected, NULL);

/* Multi-item create workflow. */
DECLARE @CreatedTwoItems BIT = 0;
DECLARE @CreatedPaymentMatches BIT = 0;
DECLARE @CreatedExpectedDateMatches BIT = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @StartDate DATE = DATEADD(DAY, 10, CONVERT(DATE, SYSDATETIME()));
    DECLARE @EndDateOne DATE = DATEADD(DAY, 12, CONVERT(DATE, SYSDATETIME()));
    DECLARE @EndDateTwo DATE = DATEADD(DAY, 13, CONVERT(DATE, SYSDATETIME()));
    DECLARE @Items dbo.RentalItemRequest;
    DECLARE @Created TABLE(NewOrderID INT, ItemCount INT, ExpectedReturnDate DATE);
    INSERT @Items VALUES(1, @StartDate, @EndDateOne), (4, @StartDate, @EndDateTwo);
    INSERT @Created EXEC dbo.sp_CreateRentalOrder @CustomerID=1, @StaffID=1, @Items=@Items, @PaymentMethod='Card';
    DECLARE @NewOrderID INT = (SELECT NewOrderID FROM @Created);
    SET @CreatedTwoItems = IIF((SELECT COUNT(*) FROM dbo.RentalOrderDetails WHERE OrderID=@NewOrderID) = 2, 1, 0);
    SET @CreatedPaymentMatches = IIF(
        (SELECT Amount FROM dbo.Payments WHERE OrderID=@NewOrderID AND PaymentType='Rental')
        = (SELECT SUM(LineTotal) FROM dbo.RentalOrderDetails WHERE OrderID=@NewOrderID), 1, 0
    );
    SET @CreatedExpectedDateMatches = IIF(
        (SELECT ExpectedReturnDate FROM dbo.RentalOrders WHERE OrderID=@NewOrderID) = @EndDateTwo, 1, 0
    );
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT #Results VALUES(N'Create-order procedure supports multiple variants', @CreatedTwoItems, NULL);
INSERT #Results VALUES(N'Create-order payment equals the sum of line totals', @CreatedPaymentMatches, NULL);
INSERT #Results VALUES(N'Create-order ExpectedReturnDate uses the latest item end date', @CreatedExpectedDateMatches, NULL);

SET @Rejected = 0;
BEGIN TRY
    DECLARE @NoItems dbo.RentalItemRequest;
    EXEC dbo.sp_CreateRentalOrder @CustomerID=1, @StaffID=1, @Items=@NoItems, @PaymentMethod='Cash';
END TRY
BEGIN CATCH
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Create-order procedure rejects an empty item list', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    DECLARE @MissingVariantItems dbo.RentalItemRequest;
    DECLARE @FutureStart DATE = DATEADD(DAY, 10, CONVERT(DATE, SYSDATETIME()));
    INSERT @MissingVariantItems VALUES(999999, @FutureStart, DATEADD(DAY, 2, @FutureStart));
    EXEC dbo.sp_CreateRentalOrder @CustomerID=1, @StaffID=1, @Items=@MissingVariantItems, @PaymentMethod='Cash';
END TRY
BEGIN CATCH
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Create-order procedure rejects a missing variant', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    EXEC dbo.sp_ReturnRentalOrder @OrderID=999999, @ActualReturnDate='2026-08-01';
END TRY
BEGIN CATCH
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Return procedure rejects a missing order', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    EXEC dbo.sp_ReturnRentalOrder @OrderID=3, @ActualReturnDate='2026-05-29';
END TRY
BEGIN CATCH
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Return procedure rejects an order that is only reserved', @Rejected, NULL);

DECLARE @LateReturnWorks BIT = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @ReturnResult TABLE(ReturnedOrderID INT, LateFeeCreated DECIMAL(19,2));
    INSERT @ReturnResult EXEC dbo.sp_ReturnRentalOrder @OrderID=1, @ActualReturnDate='2026-05-26', @LateFeePaymentMethod='Cash';
    SET @LateReturnWorks = IIF(
        (SELECT Status FROM dbo.RentalOrders WHERE OrderID=1) = 'Returned'
        AND EXISTS (SELECT 1 FROM dbo.Payments WHERE OrderID=1 AND PaymentType='LateFee' AND Amount=100000 AND PaymentStatus='Pending')
        AND (SELECT AvailabilityStatus FROM dbo.CostumeVariants WHERE VariantID=2) = 'Available',
        1, 0
    );
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT #Results VALUES(N'Late return creates a pending penalty and releases inventory', @LateReturnWorks, NULL);

DECLARE @MaintenanceWorkflowWorks BIT = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @MaintenanceResult TABLE(NewMaintenanceID INT);
    DECLARE @CloseResult TABLE(ClosedMaintenanceID INT);
    DECLARE @MaintenanceStart DATE = CONVERT(DATE, SYSDATETIME());
    INSERT @MaintenanceResult EXEC dbo.sp_AddMaintenanceRecord
        @VariantID=4, @StaffID=1, @StartDate=@MaintenanceStart,
        @IssueDescription=N'Regression inspection', @ActionTaken=N'Inspecting', @Cost=0;
    DECLARE @NewMaintenanceID INT = (SELECT NewMaintenanceID FROM @MaintenanceResult);
    DECLARE @WasMaintenance BIT = IIF((SELECT AvailabilityStatus FROM dbo.CostumeVariants WHERE VariantID=4)='Maintenance',1,0);
    INSERT @CloseResult EXEC dbo.sp_CloseMaintenanceRecord
        @MaintenanceID=@NewMaintenanceID, @EndDate=@MaintenanceStart,
        @ActionTaken=N'Inspection completed', @FinalCost=25000;
    SET @MaintenanceWorkflowWorks = IIF(
        @WasMaintenance = 1
        AND (SELECT AvailabilityStatus FROM dbo.CostumeVariants WHERE VariantID=4)='Available'
        AND EXISTS (SELECT 1 FROM dbo.MaintenanceRecords WHERE MaintenanceID=@NewMaintenanceID AND Status='Closed' AND Cost=25000),
        1, 0
    );
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
INSERT #Results VALUES(N'Maintenance procedures keep record and variant state synchronized', @MaintenanceWorkflowWorks, NULL);

SET @Rejected = 0;
BEGIN TRY
    EXEC dbo.sp_GenerateRevenueSummary @FromDate='2026-06-30', @ToDate='2026-04-01';
END TRY
BEGIN CATCH
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Revenue procedure rejects a reversed date range', @Rejected, NULL);

SET @Rejected = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @DeleteOrderID INT;
    DECLARE @DeleteStart DATE = DATEADD(DAY, 20, CONVERT(DATE, SYSDATETIME()));
    INSERT dbo.RentalOrders(CustomerID, StaffID, Status, ExpectedReturnDate)
    VALUES(2, 1, 'Reserved', DATEADD(DAY, 2, @DeleteStart));
    SET @DeleteOrderID = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.RentalOrderDetails
        (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
    VALUES(@DeleteOrderID, 4, @DeleteStart, DATEADD(DAY,2,@DeleteStart), 250000,600000,100000);
    DELETE dbo.RentalOrderDetails WHERE OrderID=@DeleteOrderID;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    SET @Rejected = 1;
END CATCH;
INSERT #Results VALUES(N'Deleting the final detail from an active order is rejected', @Rejected, NULL);

INSERT #Results(TestName, Passed, Detail)
SELECT N'Multiple payment records per order remain supported',
       IIF((SELECT COUNT(*) FROM dbo.Payments WHERE OrderID=2) = 2, 1, 0), NULL;

/* Final result. */
SELECT
    CASE WHEN Passed = 1 THEN 'PASS' ELSE 'FAIL' END AS Status,
    TestName,
    COALESCE(Detail, N'') AS Detail
FROM #Results
ORDER BY TestID;

DECLARE @Passed INT = (SELECT COUNT(*) FROM #Results WHERE Passed = 1);
DECLARE @Failed INT = (SELECT COUNT(*) FROM #Results WHERE Passed = 0);

PRINT CONCAT('RESULT: ', @Passed, ' passed, ', @Failed, ' failed');

IF @Failed > 0
    THROW 51000, 'Database verification failed.', 1;
GO
