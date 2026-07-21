/*
  Course: DBI202 - Database Systems
  Group: 3
  Project: Cosplay Costume Rental Management System
  Purpose: Queries, functions, procedures, triggers, views, and indexes.
  Requirement: Run CosplayRentalDB_Group3.sql first.
*/

USE CosplayRentalDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================
   SECTION A - CLEAN REBUILD OF PROGRAMMABLE OBJECTS
   ============================================================ */

DROP TRIGGER IF EXISTS dbo.trg_ValidateUserSubtype;
DROP TRIGGER IF EXISTS dbo.trg_ValidateStaffRole;
DROP TRIGGER IF EXISTS dbo.trg_ValidateCustomerRole;
DROP TRIGGER IF EXISTS dbo.trg_ValidateMaintenanceRecords;
DROP TRIGGER IF EXISTS dbo.trg_ValidateRentalOrders;
DROP TRIGGER IF EXISTS dbo.trg_ValidateRentalDetails;
DROP VIEW IF EXISTS dbo.vw_OrderFinancialSummary;
DROP VIEW IF EXISTS dbo.vw_AvailableCostumeVariants;
DROP VIEW IF EXISTS dbo.vw_RevenueByMonth;
DROP VIEW IF EXISTS dbo.vw_RentalHistory;
DROP PROCEDURE IF EXISTS dbo.sp_CloseMaintenanceRecord;
DROP PROCEDURE IF EXISTS dbo.sp_GenerateRevenueSummary;
DROP PROCEDURE IF EXISTS dbo.sp_AddMaintenanceRecord;
DROP PROCEDURE IF EXISTS dbo.sp_ReturnRentalOrder;
DROP PROCEDURE IF EXISTS dbo.sp_CreateRentalOrder;
IF TYPE_ID(N'dbo.RentalItemRequest') IS NOT NULL DROP TYPE dbo.RentalItemRequest;
DROP FUNCTION IF EXISTS dbo.fn_CheckVariantAvailable;
DROP FUNCTION IF EXISTS dbo.fn_GetCustomerActiveRentalCount;
DROP FUNCTION IF EXISTS dbo.fn_CalculateLateFee;
DROP FUNCTION IF EXISTS dbo.fn_CalculateRentalLineTotal;
GO

/* ============================================================
   SECTION B - USER-DEFINED FUNCTIONS
   ============================================================ */

CREATE FUNCTION dbo.fn_CalculateRentalLineTotal
(
    @StartDate DATE,
    @EndDate DATE,
    @DailyRate DECIMAL(12,2),
    @DepositAmount DECIMAL(12,2)
)
RETURNS DECIMAL(19,2)
AS
BEGIN
    IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate >= @EndDate
       OR @DailyRate IS NULL OR @DailyRate <= 0
       OR @DepositAmount IS NULL OR @DepositAmount < 0
        RETURN 0;

    RETURN CONVERT(DECIMAL(19,2), DATEDIFF(DAY, @StartDate, @EndDate))
           * @DailyRate + @DepositAmount;
END;
GO

CREATE FUNCTION dbo.fn_CalculateLateFee
(
    @ExpectedReturnDate DATE,
    @ActualReturnDate DATE,
    @LateFeePerDay DECIMAL(12,2)
)
RETURNS DECIMAL(19,2)
AS
BEGIN
    IF @ExpectedReturnDate IS NULL OR @ActualReturnDate IS NULL
       OR @ActualReturnDate <= @ExpectedReturnDate
       OR @LateFeePerDay IS NULL OR @LateFeePerDay < 0
        RETURN 0;

    RETURN CONVERT(DECIMAL(19,2), DATEDIFF(DAY, @ExpectedReturnDate, @ActualReturnDate))
           * @LateFeePerDay;
END;
GO

CREATE FUNCTION dbo.fn_GetCustomerActiveRentalCount(@CustomerID INT)
RETURNS INT
AS
BEGIN
    DECLARE @ActiveCount INT;

    SELECT @ActiveCount = COUNT(*)
    FROM dbo.RentalOrders
    WHERE CustomerID = @CustomerID
      AND Status IN ('Reserved','CheckedOut','Overdue');

    RETURN ISNULL(@ActiveCount, 0);
END;
GO

CREATE FUNCTION dbo.fn_CheckVariantAvailable
(
    @VariantID INT,
    @StartDate DATE,
    @EndDate DATE
)
RETURNS BIT
AS
BEGIN
    IF @VariantID IS NULL OR @StartDate IS NULL OR @EndDate IS NULL OR @StartDate >= @EndDate
        RETURN 0;

    IF NOT EXISTS (SELECT 1 FROM dbo.CostumeVariants WHERE VariantID = @VariantID)
        RETURN 0;

    IF EXISTS (
        SELECT 1
        FROM dbo.CostumeVariants
        WHERE VariantID = @VariantID
          AND AvailabilityStatus IN ('Maintenance','Retired')
    )
        RETURN 0;

    IF EXISTS (
        SELECT 1
        FROM dbo.RentalOrderDetails d
        JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
        WHERE d.VariantID = @VariantID
          AND o.Status IN ('Reserved','CheckedOut','Overdue')
          AND d.RentalStartDate < @EndDate
          AND @StartDate < d.RentalEndDate
    )
        RETURN 0;

    RETURN 1;
END;
GO

/* A table-valued parameter allows one order to contain one or more variants. */
CREATE TYPE dbo.RentalItemRequest AS TABLE
(
    VariantID INT NOT NULL PRIMARY KEY,
    RentalStartDate DATE NOT NULL,
    RentalEndDate DATE NOT NULL,
    CHECK (RentalStartDate < RentalEndDate)
);
GO

/* ============================================================
   SECTION C - INDEXES
   ============================================================ */

CREATE INDEX IX_Costumes_CategoryID
    ON dbo.Costumes(CategoryID);
CREATE INDEX IX_Costumes_PolicyID
    ON dbo.Costumes(PolicyID);
CREATE INDEX IX_Variants_CostumeAvailability
    ON dbo.CostumeVariants(CostumeID, AvailabilityStatus);
CREATE INDEX IX_RentalOrders_CustomerStatus
    ON dbo.RentalOrders(CustomerID, Status)
    INCLUDE (OrderDate, ExpectedReturnDate, ActualReturnDate);
CREATE INDEX IX_RentalOrders_StaffID
    ON dbo.RentalOrders(StaffID)
    WHERE StaffID IS NOT NULL;
CREATE INDEX IX_RentalDetails_VariantDate
    ON dbo.RentalOrderDetails(VariantID, RentalStartDate, RentalEndDate)
    INCLUDE (OrderID, DailyRate, DepositAmount, LateFeePerDay);
CREATE INDEX IX_Payments_OrderStatus
    ON dbo.Payments(OrderID, PaymentStatus)
    INCLUDE (Amount, PaymentType, PaymentDate);
CREATE INDEX IX_Payments_StatusDate
    ON dbo.Payments(PaymentStatus, PaymentDate)
    INCLUDE (Amount, PaymentType);
CREATE INDEX IX_Maintenance_VariantStatus
    ON dbo.MaintenanceRecords(VariantID, Status)
    INCLUDE (StartDate, EndDate);
CREATE INDEX IX_Maintenance_StaffDate
    ON dbo.MaintenanceRecords(StaffID, StartDate)
    WHERE StaffID IS NOT NULL;
GO

/* ============================================================
   SECTION D - STORED PROCEDURES
   ============================================================ */

CREATE PROCEDURE dbo.sp_CreateRentalOrder
    @CustomerID INT,
    @StaffID INT = NULL,
    @Items dbo.RentalItemRequest READONLY,
    @PaymentMethod VARCHAR(30) = 'EWallet'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @OrderID INT;
    DECLARE @ExpectedReturnDate DATE;
    DECLARE @ActiveLimit INT;
    DECLARE @ActiveCount INT;
    DECLARE @ItemCount INT = (SELECT COUNT(*) FROM @Items);
    DECLARE @MatchedVariantCount INT;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF @ItemCount = 0
            THROW 50001, 'A rental order must contain at least one costume variant.', 1;

        IF EXISTS (
            SELECT 1 FROM @Items
            WHERE RentalStartDate < CONVERT(DATE, SYSDATETIME())
               OR RentalStartDate >= RentalEndDate
        )
            THROW 50002, 'Rental dates are invalid or start before the order date.', 1;

        IF @PaymentMethod NOT IN ('Cash','Card','BankTransfer','EWallet')
            THROW 50003, 'Unsupported payment method.', 1;

        SELECT @ActiveLimit = ActiveRentalLimit
        FROM dbo.Customers WITH (UPDLOCK, HOLDLOCK)
        WHERE CustomerID = @CustomerID;

        IF @ActiveLimit IS NULL
            THROW 50004, 'Customer does not exist.', 1;

        IF @StaffID IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM dbo.Staff WHERE StaffID = @StaffID)
            THROW 50005, 'Staff member does not exist.', 1;

        SELECT @ActiveCount = COUNT(*)
        FROM dbo.RentalOrders WITH (UPDLOCK, HOLDLOCK, INDEX(IX_RentalOrders_CustomerStatus))
        WHERE CustomerID = @CustomerID
          AND Status IN ('Reserved','CheckedOut','Overdue');

        IF @ActiveCount >= @ActiveLimit
            THROW 50006, 'Customer active rental limit exceeded.', 1;

        SELECT @MatchedVariantCount = COUNT(*)
        FROM dbo.CostumeVariants v WITH (UPDLOCK, HOLDLOCK)
        JOIN @Items i ON i.VariantID = v.VariantID;

        IF @MatchedVariantCount <> @ItemCount
            THROW 50007, 'At least one requested variant does not exist.', 1;

        IF EXISTS (
            SELECT 1
            FROM @Items i
            JOIN dbo.CostumeVariants v ON v.VariantID = i.VariantID
            WHERE v.AvailabilityStatus IN ('Maintenance','Retired')
        )
            THROW 50008, 'A requested variant is under maintenance or retired.', 1;

        IF EXISTS (
            SELECT 1
            FROM @Items i
            JOIN dbo.RentalOrderDetails d WITH (UPDLOCK, HOLDLOCK, INDEX(IX_RentalDetails_VariantDate))
              ON d.VariantID = i.VariantID
             AND d.RentalStartDate < i.RentalEndDate
             AND i.RentalStartDate < d.RentalEndDate
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE o.Status IN ('Reserved','CheckedOut','Overdue')
        )
            THROW 50009, 'A requested rental period overlaps an active order.', 1;

        SELECT @ExpectedReturnDate = MAX(RentalEndDate) FROM @Items;

        INSERT INTO dbo.RentalOrders (CustomerID, StaffID, Status, ExpectedReturnDate)
        VALUES (@CustomerID, @StaffID, 'Reserved', @ExpectedReturnDate);

        SET @OrderID = CONVERT(INT, SCOPE_IDENTITY());

        INSERT INTO dbo.RentalOrderDetails
            (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
        SELECT
            @OrderID,
            i.VariantID,
            i.RentalStartDate,
            i.RentalEndDate,
            p.DailyRate,
            p.DepositAmount,
            p.LateFeePerDay
        FROM @Items i
        JOIN dbo.CostumeVariants v ON v.VariantID = i.VariantID
        JOIN dbo.Costumes c ON c.CostumeID = v.CostumeID
        JOIN dbo.PricingPolicies p ON p.PolicyID = c.PolicyID;

        INSERT INTO dbo.Payments
            (OrderID, Amount, PaymentMethod, PaymentStatus, PaymentType)
        SELECT @OrderID, SUM(LineTotal), @PaymentMethod, 'Pending', 'Rental'
        FROM dbo.RentalOrderDetails
        WHERE OrderID = @OrderID;

        COMMIT TRANSACTION;

        SELECT @OrderID AS NewOrderID, @ItemCount AS ItemCount, @ExpectedReturnDate AS ExpectedReturnDate;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE PROCEDURE dbo.sp_ReturnRentalOrder
    @OrderID INT,
    @ActualReturnDate DATE,
    @LateFeePaymentMethod VARCHAR(30) = 'EWallet'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @OrderDate DATE;
    DECLARE @Status VARCHAR(20);
    DECLARE @LateFee DECIMAL(19,2);

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT
            @OrderDate = CONVERT(DATE, OrderDate),
            @Status = Status
        FROM dbo.RentalOrders WITH (UPDLOCK, HOLDLOCK)
        WHERE OrderID = @OrderID;

        IF @Status IS NULL
            THROW 50020, 'Rental order does not exist.', 1;

        IF @Status NOT IN ('CheckedOut','Overdue')
            THROW 50021, 'Only checked-out or overdue orders can be returned.', 1;

        IF @ActualReturnDate IS NULL OR @ActualReturnDate < @OrderDate
            THROW 50022, 'Actual return date is invalid.', 1;

        IF @LateFeePaymentMethod NOT IN ('Cash','Card','BankTransfer','EWallet')
            THROW 50023, 'Unsupported late-fee payment method.', 1;

        SELECT @LateFee = ISNULL(SUM(
            dbo.fn_CalculateLateFee(RentalEndDate, @ActualReturnDate, LateFeePerDay)
        ), 0)
        FROM dbo.RentalOrderDetails
        WHERE OrderID = @OrderID;

        UPDATE dbo.RentalOrders
        SET Status = 'Returned', ActualReturnDate = @ActualReturnDate
        WHERE OrderID = @OrderID;

        IF @LateFee > 0
        BEGIN
            INSERT INTO dbo.Payments
                (OrderID, Amount, PaymentMethod, PaymentStatus, PaymentType)
            VALUES
                (@OrderID, @LateFee, @LateFeePaymentMethod, 'Pending', 'LateFee');
        END;

        COMMIT TRANSACTION;

        SELECT @OrderID AS ReturnedOrderID, @LateFee AS LateFeeCreated;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE PROCEDURE dbo.sp_AddMaintenanceRecord
    @VariantID INT,
    @StaffID INT,
    @StartDate DATE,
    @IssueDescription NVARCHAR(255),
    @ActionTaken NVARCHAR(255) = NULL,
    @Cost DECIMAL(12,2) = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @VariantStatus VARCHAR(20);
    DECLARE @MaintenanceID INT;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @VariantStatus = AvailabilityStatus
        FROM dbo.CostumeVariants WITH (UPDLOCK, HOLDLOCK)
        WHERE VariantID = @VariantID;

        IF @VariantStatus IS NULL
            THROW 50030, 'Costume variant does not exist.', 1;

        IF @VariantStatus = 'Retired'
            THROW 50031, 'A retired variant cannot enter maintenance.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.Staff WHERE StaffID = @StaffID)
            THROW 50032, 'Staff member does not exist.', 1;

        IF @StartDate IS NULL OR @IssueDescription IS NULL
           OR LEN(LTRIM(RTRIM(@IssueDescription))) < 3 OR @Cost < 0
            THROW 50033, 'Maintenance input is invalid.', 1;

        IF EXISTS (
            SELECT 1
            FROM dbo.MaintenanceRecords WITH (UPDLOCK, HOLDLOCK, INDEX(IX_Maintenance_VariantStatus))
            WHERE VariantID = @VariantID
              AND Status IN ('Open','InProgress')
        )
            THROW 50034, 'The variant already has an open maintenance record.', 1;

        IF EXISTS (
            SELECT 1
            FROM dbo.RentalOrderDetails d WITH (UPDLOCK, HOLDLOCK, INDEX(IX_RentalDetails_VariantDate))
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE d.VariantID = @VariantID
              AND o.Status IN ('Reserved','CheckedOut','Overdue')
        )
            THROW 50035, 'An actively reserved or rented variant cannot enter maintenance.', 1;

        INSERT INTO dbo.MaintenanceRecords
            (VariantID, StaffID, StartDate, IssueDescription, ActionTaken, Cost, Status)
        VALUES
            (@VariantID, @StaffID, @StartDate, @IssueDescription, @ActionTaken, @Cost, 'InProgress');

        SET @MaintenanceID = CONVERT(INT, SCOPE_IDENTITY());

        COMMIT TRANSACTION;

        SELECT @MaintenanceID AS NewMaintenanceID;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE PROCEDURE dbo.sp_CloseMaintenanceRecord
    @MaintenanceID INT,
    @EndDate DATE,
    @ActionTaken NVARCHAR(255),
    @FinalCost DECIMAL(12,2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @StartDate DATE;
    DECLARE @Status VARCHAR(20);

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @StartDate = StartDate, @Status = Status
        FROM dbo.MaintenanceRecords WITH (UPDLOCK, HOLDLOCK)
        WHERE MaintenanceID = @MaintenanceID;

        IF @Status IS NULL
            THROW 50040, 'Maintenance record does not exist.', 1;

        IF @Status = 'Closed'
            THROW 50041, 'Maintenance record is already closed.', 1;

        IF @EndDate IS NULL OR @EndDate < @StartDate
           OR @ActionTaken IS NULL OR LEN(LTRIM(RTRIM(@ActionTaken))) < 3
           OR @FinalCost < 0
            THROW 50042, 'Maintenance closing data is invalid.', 1;

        UPDATE dbo.MaintenanceRecords
        SET EndDate = @EndDate,
            ActionTaken = @ActionTaken,
            Cost = COALESCE(@FinalCost, Cost),
            Status = 'Closed'
        WHERE MaintenanceID = @MaintenanceID;

        COMMIT TRANSACTION;

        SELECT @MaintenanceID AS ClosedMaintenanceID;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE PROCEDURE dbo.sp_GenerateRevenueSummary
    @FromDate DATE,
    @ToDate DATE
AS
BEGIN
    SET NOCOUNT ON;

    IF @FromDate IS NULL OR @ToDate IS NULL OR @FromDate > @ToDate
        THROW 50050, 'Revenue date range is invalid.', 1;

    SELECT
        YEAR(PaymentDate) AS RevenueYear,
        MONTH(PaymentDate) AS RevenueMonth,
        COUNT(*) AS NumberOfPaidPayments,
        SUM(Amount) AS TotalRevenue
    FROM dbo.Payments
    WHERE PaymentStatus = 'Paid'
      AND PaymentDate >= @FromDate
      AND PaymentDate < DATEADD(DAY, 1, @ToDate)
    GROUP BY YEAR(PaymentDate), MONTH(PaymentDate)
    ORDER BY RevenueYear, RevenueMonth;
END;
GO

/* ============================================================
   SECTION E - SET-BASED, MULTI-ROW-SAFE TRIGGERS
   ============================================================ */

CREATE TRIGGER dbo.trg_ValidateRentalDetails
ON dbo.RentalOrderDetails
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.RentalOrders o ON o.OrderID = i.OrderID
        WHERE i.RentalStartDate < CONVERT(DATE, o.OrderDate)
    )
        THROW 50100, 'Rental detail cannot start before its order date.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.RentalOrders io ON io.OrderID = i.OrderID
        JOIN dbo.CostumeVariants v ON v.VariantID = i.VariantID
        WHERE io.Status IN ('Reserved','CheckedOut','Overdue')
          AND v.AvailabilityStatus IN ('Maintenance','Retired')
    )
        THROW 50101, 'Maintenance or retired variants cannot be placed in active orders.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.RentalOrders io ON io.OrderID = i.OrderID
        JOIN dbo.RentalOrderDetails d WITH (UPDLOCK, HOLDLOCK, INDEX(IX_RentalDetails_VariantDate))
          ON d.VariantID = i.VariantID
         AND d.DetailID <> i.DetailID
        JOIN dbo.RentalOrders existingOrder ON existingOrder.OrderID = d.OrderID
        WHERE io.Status IN ('Reserved','CheckedOut','Overdue')
          AND existingOrder.Status IN ('Reserved','CheckedOut','Overdue')
          AND d.RentalStartDate < i.RentalEndDate
          AND i.RentalStartDate < d.RentalEndDate
    )
        THROW 50102, 'Overlapping active rental period detected for a costume variant.', 1;

    IF EXISTS (
        SELECT 1
        FROM deleted d
        JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
        WHERE o.Status IN ('Reserved','CheckedOut','Overdue')
          AND NOT EXISTS (
              SELECT 1 FROM dbo.RentalOrderDetails remaining WHERE remaining.OrderID = d.OrderID
          )
    )
        THROW 50103, 'An active rental order must retain at least one detail.', 1;

    ;WITH AffectedVariants AS (
        SELECT VariantID FROM inserted
        UNION
        SELECT VariantID FROM deleted
    )
    UPDATE v
    SET AvailabilityStatus = CASE
        WHEN v.AvailabilityStatus = 'Retired' THEN 'Retired'
        WHEN EXISTS (
            SELECT 1 FROM dbo.MaintenanceRecords m
            WHERE m.VariantID = v.VariantID AND m.Status IN ('Open','InProgress')
        ) THEN 'Maintenance'
        WHEN EXISTS (
            SELECT 1 FROM dbo.RentalOrderDetails d
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE d.VariantID = v.VariantID AND o.Status IN ('CheckedOut','Overdue')
        ) THEN 'Rented'
        WHEN EXISTS (
            SELECT 1 FROM dbo.RentalOrderDetails d
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE d.VariantID = v.VariantID AND o.Status = 'Reserved'
        ) THEN 'Reserved'
        ELSE 'Available'
    END
    FROM dbo.CostumeVariants v
    JOIN AffectedVariants a ON a.VariantID = v.VariantID;
END;
GO

CREATE TRIGGER dbo.trg_ValidateRentalOrders
ON dbo.RentalOrders
AFTER INSERT, UPDATE
AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.Customers c ON c.CustomerID = i.CustomerID
        CROSS APPLY (
            SELECT COUNT(*) AS ActiveCount
            FROM dbo.RentalOrders o WITH (UPDLOCK, HOLDLOCK, INDEX(IX_RentalOrders_CustomerStatus))
            WHERE o.CustomerID = i.CustomerID
              AND o.Status IN ('Reserved','CheckedOut','Overdue')
        ) counts
        WHERE i.Status IN ('Reserved','CheckedOut','Overdue')
          AND counts.ActiveCount > c.ActiveRentalLimit
    )
        THROW 50110, 'Customer active rental limit exceeded.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.RentalOrderDetails ownDetail ON ownDetail.OrderID = i.OrderID
        JOIN dbo.CostumeVariants v ON v.VariantID = ownDetail.VariantID
        WHERE i.Status IN ('Reserved','CheckedOut','Overdue')
          AND v.AvailabilityStatus IN ('Maintenance','Retired')
    )
        THROW 50111, 'An active order cannot contain a maintenance or retired variant.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.RentalOrderDetails ownDetail ON ownDetail.OrderID = i.OrderID
        JOIN dbo.RentalOrderDetails otherDetail WITH (UPDLOCK, HOLDLOCK, INDEX(IX_RentalDetails_VariantDate))
          ON otherDetail.VariantID = ownDetail.VariantID
         AND otherDetail.OrderID <> i.OrderID
        JOIN dbo.RentalOrders otherOrder ON otherOrder.OrderID = otherDetail.OrderID
        WHERE i.Status IN ('Reserved','CheckedOut','Overdue')
          AND otherOrder.Status IN ('Reserved','CheckedOut','Overdue')
          AND otherDetail.RentalStartDate < ownDetail.RentalEndDate
          AND ownDetail.RentalStartDate < otherDetail.RentalEndDate
    )
        THROW 50112, 'Activating this order would create an overlapping rental.', 1;

    ;WITH AffectedVariants AS (
        SELECT DISTINCT d.VariantID
        FROM inserted i
        JOIN dbo.RentalOrderDetails d ON d.OrderID = i.OrderID
    )
    UPDATE v
    SET AvailabilityStatus = CASE
        WHEN v.AvailabilityStatus = 'Retired' THEN 'Retired'
        WHEN EXISTS (
            SELECT 1 FROM dbo.MaintenanceRecords m
            WHERE m.VariantID = v.VariantID AND m.Status IN ('Open','InProgress')
        ) THEN 'Maintenance'
        WHEN EXISTS (
            SELECT 1 FROM dbo.RentalOrderDetails d
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE d.VariantID = v.VariantID AND o.Status IN ('CheckedOut','Overdue')
        ) THEN 'Rented'
        WHEN EXISTS (
            SELECT 1 FROM dbo.RentalOrderDetails d
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE d.VariantID = v.VariantID AND o.Status = 'Reserved'
        ) THEN 'Reserved'
        ELSE 'Available'
    END
    FROM dbo.CostumeVariants v
    JOIN AffectedVariants a ON a.VariantID = v.VariantID;
END;
GO

CREATE TRIGGER dbo.trg_ValidateMaintenanceRecords
ON dbo.MaintenanceRecords
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    IF ROWCOUNT_BIG() = 0 RETURN;
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT m.VariantID
        FROM dbo.MaintenanceRecords m WITH (UPDLOCK, HOLDLOCK, INDEX(IX_Maintenance_VariantStatus))
        WHERE m.Status IN ('Open','InProgress')
          AND m.VariantID IN (SELECT VariantID FROM inserted)
        GROUP BY m.VariantID
        HAVING COUNT(*) > 1
    )
        THROW 50120, 'A variant can have only one open maintenance record.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN dbo.RentalOrderDetails d ON d.VariantID = i.VariantID
        JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
        WHERE i.Status IN ('Open','InProgress')
          AND o.Status IN ('Reserved','CheckedOut','Overdue')
    )
        THROW 50121, 'An actively reserved or rented variant cannot enter maintenance.', 1;

    ;WITH AffectedVariants AS (
        SELECT VariantID FROM inserted
        UNION
        SELECT VariantID FROM deleted
    )
    UPDATE v
    SET AvailabilityStatus = CASE
        WHEN v.AvailabilityStatus = 'Retired' THEN 'Retired'
        WHEN EXISTS (
            SELECT 1 FROM dbo.MaintenanceRecords m
            WHERE m.VariantID = v.VariantID AND m.Status IN ('Open','InProgress')
        ) THEN 'Maintenance'
        WHEN EXISTS (
            SELECT 1 FROM dbo.RentalOrderDetails d
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE d.VariantID = v.VariantID AND o.Status IN ('CheckedOut','Overdue')
        ) THEN 'Rented'
        WHEN EXISTS (
            SELECT 1 FROM dbo.RentalOrderDetails d
            JOIN dbo.RentalOrders o ON o.OrderID = d.OrderID
            WHERE d.VariantID = v.VariantID AND o.Status = 'Reserved'
        ) THEN 'Reserved'
        ELSE 'Available'
    END
    FROM dbo.CostumeVariants v
    JOIN AffectedVariants a ON a.VariantID = v.VariantID;
END;
GO

CREATE TRIGGER dbo.trg_ValidateCustomerRole
ON dbo.Customers
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i JOIN dbo.Users u ON u.UserID = i.UserID
        WHERE u.Role <> 'Customer'
    )
        THROW 50130, 'A customer profile must reference a user with role Customer.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        CROSS APPLY (
            SELECT COUNT(*) AS ActiveCount
            FROM dbo.RentalOrders o WITH (UPDLOCK, HOLDLOCK, INDEX(IX_RentalOrders_CustomerStatus))
            WHERE o.CustomerID = i.CustomerID
              AND o.Status IN ('Reserved','CheckedOut','Overdue')
        ) counts
        WHERE counts.ActiveCount > i.ActiveRentalLimit
    )
        THROW 50133, 'Active rental limit cannot be lower than the current active-order count.', 1;
END;
GO

CREATE TRIGGER dbo.trg_ValidateStaffRole
ON dbo.Staff
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i JOIN dbo.Users u ON u.UserID = i.UserID
        WHERE u.Role <> 'Staff'
    )
        THROW 50131, 'A staff profile must reference a user with role Staff.', 1;
END;
GO

CREATE TRIGGER dbo.trg_ValidateUserSubtype
ON dbo.Users
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i JOIN dbo.Customers c ON c.UserID = i.UserID
        WHERE i.Role <> 'Customer'
    )
       OR EXISTS (
        SELECT 1 FROM inserted i JOIN dbo.Staff s ON s.UserID = i.UserID
        WHERE i.Role <> 'Staff'
    )
        THROW 50132, 'User role conflicts with an existing customer or staff profile.', 1;
END;
GO

/* ============================================================
   SECTION F - VIEWS
   ============================================================ */

CREATE VIEW dbo.vw_RentalHistory AS
SELECT
    o.OrderID,
    u.FullName AS CustomerName,
    o.Status AS OrderStatus,
    d.RentalStartDate,
    d.RentalEndDate,
    o.ActualReturnDate,
    co.CostumeName,
    co.CharacterName,
    v.SizeCode,
    d.LineTotal AS BaseLineTotal,
    dbo.fn_CalculateLateFee(d.RentalEndDate, o.ActualReturnDate, d.LateFeePerDay) AS CalculatedLateFee,
    d.LineTotal + dbo.fn_CalculateLateFee(d.RentalEndDate, o.ActualReturnDate, d.LateFeePerDay) AS TotalDue
FROM dbo.RentalOrders o
JOIN dbo.Customers cu ON cu.CustomerID = o.CustomerID
JOIN dbo.Users u ON u.UserID = cu.UserID
JOIN dbo.RentalOrderDetails d ON d.OrderID = o.OrderID
JOIN dbo.CostumeVariants v ON v.VariantID = d.VariantID
JOIN dbo.Costumes co ON co.CostumeID = v.CostumeID;
GO

CREATE VIEW dbo.vw_RevenueByMonth AS
SELECT
    YEAR(PaymentDate) AS RevenueYear,
    MONTH(PaymentDate) AS RevenueMonth,
    COUNT(*) AS PaidPaymentCount,
    SUM(Amount) AS TotalRevenue
FROM dbo.Payments
WHERE PaymentStatus = 'Paid'
GROUP BY YEAR(PaymentDate), MONTH(PaymentDate);
GO

CREATE VIEW dbo.vw_AvailableCostumeVariants AS
SELECT
    v.VariantID,
    co.CostumeName,
    co.CharacterName,
    co.Theme,
    v.SizeCode,
    v.Color,
    p.DailyRate,
    p.DepositAmount,
    p.LateFeePerDay
FROM dbo.CostumeVariants v
JOIN dbo.Costumes co ON co.CostumeID = v.CostumeID
JOIN dbo.PricingPolicies p ON p.PolicyID = co.PolicyID
WHERE v.AvailabilityStatus = 'Available';
GO

CREATE VIEW dbo.vw_OrderFinancialSummary AS
SELECT
    o.OrderID,
    o.Status AS OrderStatus,
    ISNULL(lines.RentalCharge, 0) AS RentalCharge,
    ISNULL(payments.PaidAmount, 0) AS PaidAmount,
    ISNULL(payments.PendingAmount, 0) AS PendingAmount,
    ISNULL(payments.RefundedAmount, 0) AS RefundedAmount
FROM dbo.RentalOrders o
OUTER APPLY (
    SELECT SUM(d.LineTotal) AS RentalCharge
    FROM dbo.RentalOrderDetails d
    WHERE d.OrderID = o.OrderID
) lines
OUTER APPLY (
    SELECT
        SUM(CASE WHEN p.PaymentStatus = 'Paid' THEN p.Amount ELSE 0 END) AS PaidAmount,
        SUM(CASE WHEN p.PaymentStatus = 'Pending' THEN p.Amount ELSE 0 END) AS PendingAmount,
        SUM(CASE WHEN p.PaymentStatus = 'Refunded' THEN p.Amount ELSE 0 END) AS RefundedAmount
    FROM dbo.Payments p
    WHERE p.OrderID = o.OrderID
) payments;
GO

/* ============================================================
   SECTION G - BASIC, INTERMEDIATE, AND ADVANCED QUERIES
   ============================================================ */

-- G1. Select all records from each core table.
SELECT * FROM dbo.Users;
SELECT * FROM dbo.Customers;
SELECT * FROM dbo.Staff;
SELECT * FROM dbo.Categories;
SELECT * FROM dbo.PricingPolicies;
SELECT * FROM dbo.Costumes;
SELECT * FROM dbo.CostumeVariants;
SELECT * FROM dbo.RentalOrders;
SELECT * FROM dbo.RentalOrderDetails;
SELECT * FROM dbo.Payments;
SELECT * FROM dbo.MaintenanceRecords;
GO

-- G2. WHERE examples.
SELECT UserID, FullName, Email FROM dbo.Users WHERE Role = 'Customer';
SELECT CustomerID, ActiveRentalLimit FROM dbo.Customers WHERE ActiveRentalLimit >= 3;
SELECT StaffID, Position FROM dbo.Staff WHERE Position LIKE N'%Staff%';
SELECT CategoryID, CategoryName FROM dbo.Categories WHERE CategoryName IN (N'Anime', N'Game');
SELECT PolicyID, PolicyName, DailyRate FROM dbo.PricingPolicies WHERE DailyRate BETWEEN 100000 AND 300000;
SELECT CostumeID, CostumeName, CharacterName FROM dbo.Costumes WHERE Theme LIKE N'%Naruto%';
SELECT VariantID, CostumeID, SizeCode FROM dbo.CostumeVariants WHERE AvailabilityStatus = 'Available';
SELECT OrderID, CustomerID, Status FROM dbo.RentalOrders WHERE Status IN ('Reserved','CheckedOut','Overdue');
SELECT DetailID, OrderID, VariantID FROM dbo.RentalOrderDetails WHERE RentalStartDate >= '2026-05-01';
SELECT PaymentID, Amount, PaymentStatus FROM dbo.Payments WHERE PaymentStatus = 'Paid' AND Amount > 500000;
SELECT MaintenanceID, VariantID, Status FROM dbo.MaintenanceRecords WHERE Status <> 'Closed';
GO

-- G3. ORDER BY examples.
SELECT FullName, Role, CreatedAt FROM dbo.Users ORDER BY CreatedAt DESC;
SELECT CustomerID, ActiveRentalLimit FROM dbo.Customers ORDER BY ActiveRentalLimit DESC, CustomerID;
SELECT StaffID, Position FROM dbo.Staff ORDER BY Position;
SELECT CategoryName FROM dbo.Categories ORDER BY CategoryName;
SELECT PolicyName, DailyRate FROM dbo.PricingPolicies ORDER BY DailyRate DESC;
SELECT CostumeName, CharacterName, Theme FROM dbo.Costumes ORDER BY Theme, CharacterName;
SELECT VariantID, SizeCode, AvailabilityStatus FROM dbo.CostumeVariants ORDER BY AvailabilityStatus, SizeCode;
SELECT OrderID, OrderDate, Status FROM dbo.RentalOrders ORDER BY OrderDate DESC;
SELECT DetailID, RentalStartDate, RentalEndDate, LineTotal FROM dbo.RentalOrderDetails ORDER BY RentalStartDate DESC, LineTotal DESC;
SELECT PaymentID, PaymentDate, Amount FROM dbo.Payments ORDER BY Amount DESC;
SELECT MaintenanceID, StartDate, Status, Cost FROM dbo.MaintenanceRecords ORDER BY StartDate DESC, Cost DESC;
GO

-- G4. Aggregation examples.
SELECT Role, COUNT(*) AS NumberOfUsers FROM dbo.Users GROUP BY Role;
SELECT AVG(CONVERT(DECIMAL(10,2), ActiveRentalLimit)) AS AvgActiveRentalLimit FROM dbo.Customers;
SELECT COUNT(*) AS NumberOfStaff FROM dbo.Staff;
SELECT COUNT(*) AS NumberOfCategories FROM dbo.Categories;
SELECT MIN(DailyRate) AS MinRate, MAX(DailyRate) AS MaxRate, AVG(DailyRate) AS AvgRate FROM dbo.PricingPolicies;
SELECT Theme, COUNT(*) AS CostumeCount FROM dbo.Costumes GROUP BY Theme;
SELECT AvailabilityStatus, COUNT(*) AS VariantCount FROM dbo.CostumeVariants GROUP BY AvailabilityStatus;
SELECT Status, COUNT(*) AS OrderCount FROM dbo.RentalOrders GROUP BY Status;
SELECT SUM(LineTotal) AS TotalLineAmount, AVG(LineTotal) AS AverageLineAmount FROM dbo.RentalOrderDetails;
SELECT PaymentStatus, SUM(Amount) AS TotalAmount FROM dbo.Payments GROUP BY PaymentStatus;
SELECT Status, COUNT(*) AS MaintenanceCount, SUM(Cost) AS TotalMaintenanceCost FROM dbo.MaintenanceRecords GROUP BY Status;
GO

-- G5. Join examples.
SELECT u.FullName, c.CustomerID, c.ActiveRentalLimit FROM dbo.Users u JOIN dbo.Customers c ON c.UserID = u.UserID;
SELECT u.FullName, s.Position FROM dbo.Users u JOIN dbo.Staff s ON s.UserID = u.UserID;
SELECT c.CostumeName, ca.CategoryName, p.PolicyName, p.DailyRate FROM dbo.Costumes c JOIN dbo.Categories ca ON ca.CategoryID = c.CategoryID JOIN dbo.PricingPolicies p ON p.PolicyID = c.PolicyID;
SELECT c.CostumeName, v.VariantID, v.SizeCode, v.AvailabilityStatus FROM dbo.Costumes c LEFT JOIN dbo.CostumeVariants v ON v.CostumeID = c.CostumeID;
SELECT o.OrderID, u.FullName AS CustomerName, o.Status FROM dbo.RentalOrders o JOIN dbo.Customers cu ON cu.CustomerID = o.CustomerID JOIN dbo.Users u ON u.UserID = cu.UserID;
SELECT o.OrderID, su.FullName AS StaffName, o.Status FROM dbo.RentalOrders o LEFT JOIN dbo.Staff s ON s.StaffID = o.StaffID LEFT JOIN dbo.Users su ON su.UserID = s.UserID;
SELECT o.OrderID, d.DetailID, co.CostumeName, v.SizeCode, d.LineTotal FROM dbo.RentalOrders o JOIN dbo.RentalOrderDetails d ON d.OrderID = o.OrderID JOIN dbo.CostumeVariants v ON v.VariantID = d.VariantID JOIN dbo.Costumes co ON co.CostumeID = v.CostumeID;
SELECT o.OrderID, p.PaymentID, p.Amount, p.PaymentStatus FROM dbo.RentalOrders o LEFT JOIN dbo.Payments p ON p.OrderID = o.OrderID;
SELECT m.MaintenanceID, co.CostumeName, v.SizeCode, m.Status FROM dbo.MaintenanceRecords m JOIN dbo.CostumeVariants v ON v.VariantID = m.VariantID JOIN dbo.Costumes co ON co.CostumeID = v.CostumeID;
SELECT ca.CategoryName, co.CostumeName, v.AvailabilityStatus FROM dbo.Categories ca JOIN dbo.Costumes co ON co.CategoryID = ca.CategoryID JOIN dbo.CostumeVariants v ON v.CostumeID = co.CostumeID;
GO

-- G6. Meaningful GROUP BY and HAVING examples.
SELECT Role, COUNT(*) AS UserCount FROM dbo.Users GROUP BY Role HAVING COUNT(*) >= 2;
SELECT c.CustomerID, COUNT(o.OrderID) AS OrderCount FROM dbo.Customers c LEFT JOIN dbo.RentalOrders o ON o.CustomerID = c.CustomerID GROUP BY c.CustomerID HAVING COUNT(o.OrderID) >= 2;
SELECT s.StaffID, COUNT(o.OrderID) AS ProcessedOrders FROM dbo.Staff s LEFT JOIN dbo.RentalOrders o ON o.StaffID = s.StaffID GROUP BY s.StaffID HAVING COUNT(o.OrderID) >= 1;
SELECT ca.CategoryName, COUNT(co.CostumeID) AS CostumeCount FROM dbo.Categories ca JOIN dbo.Costumes co ON co.CategoryID = ca.CategoryID GROUP BY ca.CategoryName HAVING COUNT(co.CostumeID) >= 2;
SELECT p.PolicyName, COUNT(co.CostumeID) AS CostumeCount FROM dbo.PricingPolicies p LEFT JOIN dbo.Costumes co ON co.PolicyID = p.PolicyID GROUP BY p.PolicyName HAVING COUNT(co.CostumeID) >= 2;
SELECT co.Theme, COUNT(*) AS VariantCount FROM dbo.Costumes co JOIN dbo.CostumeVariants v ON v.CostumeID = co.CostumeID GROUP BY co.Theme HAVING COUNT(*) >= 2;
SELECT AvailabilityStatus, COUNT(*) AS StatusCount FROM dbo.CostumeVariants GROUP BY AvailabilityStatus HAVING COUNT(*) >= 2;
SELECT Status, COUNT(*) AS OrderCount FROM dbo.RentalOrders GROUP BY Status HAVING COUNT(*) >= 2;
SELECT OrderID, SUM(LineTotal) AS OrderTotal FROM dbo.RentalOrderDetails GROUP BY OrderID HAVING SUM(LineTotal) > 500000;
SELECT PaymentMethod, SUM(Amount) AS TotalPaid FROM dbo.Payments WHERE PaymentStatus = 'Paid' GROUP BY PaymentMethod HAVING SUM(Amount) > 500000;
GO

-- G7. Subqueries.
SELECT * FROM dbo.Costumes WHERE PolicyID IN (SELECT PolicyID FROM dbo.PricingPolicies WHERE DailyRate >= 200000);
SELECT * FROM dbo.CostumeVariants WHERE CostumeID IN (SELECT CostumeID FROM dbo.Costumes WHERE Theme = N'Naruto');
SELECT * FROM dbo.RentalOrders WHERE CustomerID IN (SELECT CustomerID FROM dbo.Customers WHERE ActiveRentalLimit >= 3);
SELECT * FROM dbo.Payments WHERE OrderID IN (SELECT OrderID FROM dbo.RentalOrders WHERE Status <> 'Cancelled');
SELECT * FROM dbo.MaintenanceRecords WHERE VariantID IN (SELECT VariantID FROM dbo.CostumeVariants WHERE ConditionStatus IN ('Worn','Damaged'));
SELECT * FROM dbo.Users WHERE UserID IN (SELECT UserID FROM dbo.Customers);
SELECT * FROM dbo.Users WHERE UserID IN (SELECT UserID FROM dbo.Staff);
SELECT * FROM dbo.Categories WHERE CategoryID IN (SELECT CategoryID FROM dbo.Costumes GROUP BY CategoryID HAVING COUNT(*) >= 2);
SELECT * FROM (SELECT OrderID, SUM(LineTotal) AS OrderTotal FROM dbo.RentalOrderDetails GROUP BY OrderID) x WHERE x.OrderTotal > 700000;
SELECT * FROM dbo.RentalOrderDetails WHERE DailyRate > (SELECT AVG(DailyRate) FROM dbo.PricingPolicies);
GO

-- G8. Nested subqueries and quantifiers.
SELECT * FROM dbo.Costumes WHERE CostumeID IN (SELECT CostumeID FROM dbo.CostumeVariants WHERE VariantID IN (SELECT VariantID FROM dbo.RentalOrderDetails WHERE OrderID IN (SELECT OrderID FROM dbo.Payments WHERE PaymentStatus = 'Paid')));
SELECT * FROM dbo.Customers WHERE CustomerID IN (SELECT CustomerID FROM dbo.RentalOrders WHERE OrderID IN (SELECT OrderID FROM dbo.RentalOrderDetails WHERE LineTotal > (SELECT AVG(LineTotal) FROM dbo.RentalOrderDetails)));
SELECT * FROM dbo.CostumeVariants WHERE CostumeID IN (SELECT CostumeID FROM dbo.Costumes WHERE PolicyID IN (SELECT PolicyID FROM dbo.PricingPolicies WHERE DailyRate = (SELECT MAX(DailyRate) FROM dbo.PricingPolicies)));
SELECT * FROM dbo.Users WHERE UserID IN (SELECT UserID FROM dbo.Customers WHERE CustomerID IN (SELECT CustomerID FROM dbo.RentalOrders WHERE Status = 'Returned'));
SELECT * FROM dbo.RentalOrders WHERE OrderID IN (SELECT OrderID FROM dbo.Payments WHERE Amount > (SELECT AVG(Amount) FROM dbo.Payments WHERE PaymentStatus = 'Paid'));
SELECT * FROM dbo.Costumes c WHERE EXISTS (SELECT 1 FROM dbo.CostumeVariants v WHERE v.CostumeID = c.CostumeID AND v.AvailabilityStatus = 'Available');
SELECT * FROM dbo.Customers c WHERE EXISTS (SELECT 1 FROM dbo.RentalOrders o WHERE o.CustomerID = c.CustomerID);
SELECT * FROM dbo.Staff s WHERE s.StaffID IN (SELECT StaffID FROM dbo.RentalOrders WHERE StaffID IS NOT NULL);
SELECT * FROM dbo.PricingPolicies p WHERE p.DailyRate >= ALL (SELECT DailyRate FROM dbo.PricingPolicies);
SELECT * FROM dbo.Payments p WHERE p.Amount > ANY (SELECT LineTotal FROM dbo.RentalOrderDetails);
GO

-- G9. Set operations.
SELECT Email FROM dbo.Users WHERE Role = 'Customer'
UNION
SELECT Email FROM dbo.Users WHERE Role = 'Staff';

SELECT UserID FROM dbo.Users
INTERSECT
SELECT UserID FROM dbo.Customers;

SELECT UserID FROM dbo.Users
EXCEPT
SELECT UserID FROM dbo.Customers;

SELECT Theme AS Label FROM dbo.Costumes
UNION
SELECT CategoryName AS Label FROM dbo.Categories;

SELECT CONVERT(VARCHAR(20), OrderID) AS RelatedID FROM dbo.RentalOrders
INTERSECT
SELECT CONVERT(VARCHAR(20), OrderID) AS RelatedID FROM dbo.Payments;
GO

/* ============================================================
   SECTION H - NON-MUTATING EXECUTION EXAMPLES
   ============================================================ */

SELECT dbo.fn_CalculateRentalLineTotal('2026-05-20','2026-05-24',120000,300000) AS SampleLineTotal;
SELECT dbo.fn_CalculateLateFee('2026-05-15','2026-05-16',50000) AS SampleLateFee;
SELECT dbo.fn_GetCustomerActiveRentalCount(1) AS Customer1ActiveRentalCount;
SELECT dbo.fn_CheckVariantAvailable(1, '2026-07-01', '2026-07-03') AS IsVariantAvailable;
EXEC dbo.sp_GenerateRevenueSummary @FromDate = '2026-04-01', @ToDate = '2026-06-30';
SELECT TOP (10) * FROM dbo.vw_RentalHistory ORDER BY RentalStartDate DESC;
SELECT * FROM dbo.vw_RevenueByMonth ORDER BY RevenueYear, RevenueMonth;
SELECT * FROM dbo.vw_AvailableCostumeVariants ORDER BY VariantID;
SELECT * FROM dbo.vw_OrderFinancialSummary ORDER BY OrderID;
GO
