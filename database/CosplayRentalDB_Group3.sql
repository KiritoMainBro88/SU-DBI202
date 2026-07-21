/*
  Course: DBI202 - Database Systems
  Group: 3
  Project: Cosplay Costume Rental Management System
  Purpose: Rebuild the SQL Server database, constraints, and deterministic sample data.
  Verified on: SQL Server 2022 Developer Edition (16.x)
*/

USE master;
GO

SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET QUOTED_IDENTIFIER ON;
GO

IF DB_ID(N'CosplayRentalDB') IS NULL
BEGIN
    EXEC(N'CREATE DATABASE CosplayRentalDB');
END;
GO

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

/* Remove programmable objects first so the rebuild is repeatable. */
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

DROP TABLE IF EXISTS dbo.MaintenanceRecords;
DROP TABLE IF EXISTS dbo.Payments;
DROP TABLE IF EXISTS dbo.RentalOrderDetails;
DROP TABLE IF EXISTS dbo.RentalOrders;
DROP TABLE IF EXISTS dbo.CostumeVariants;
DROP TABLE IF EXISTS dbo.Costumes;
DROP TABLE IF EXISTS dbo.PricingPolicies;
DROP TABLE IF EXISTS dbo.Categories;
DROP TABLE IF EXISTS dbo.Staff;
DROP TABLE IF EXISTS dbo.Customers;
DROP TABLE IF EXISTS dbo.Users;
GO

CREATE TABLE dbo.Users (
    UserID INT IDENTITY(1,1) NOT NULL,
    FullName NVARCHAR(100) NOT NULL,
    Email VARCHAR(120) NOT NULL,
    Phone VARCHAR(20) NULL,
    Role VARCHAR(20) NOT NULL,
    CreatedAt DATETIME2(0) NOT NULL CONSTRAINT DF_Users_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT PK_Users PRIMARY KEY (UserID),
    CONSTRAINT UQ_Users_Email UNIQUE (Email),
    CONSTRAINT CK_Users_FullName CHECK (LEN(LTRIM(RTRIM(FullName))) >= 2),
    CONSTRAINT CK_Users_Email CHECK (Email LIKE '%_@_%._%'),
    CONSTRAINT CK_Users_Role CHECK (Role IN ('Customer', 'Staff', 'Admin'))
);
GO

CREATE TABLE dbo.Customers (
    CustomerID INT IDENTITY(1,1) NOT NULL,
    UserID INT NOT NULL,
    Address NVARCHAR(255) NULL,
    ActiveRentalLimit INT NOT NULL CONSTRAINT DF_Customers_ActiveRentalLimit DEFAULT 3,
    CONSTRAINT PK_Customers PRIMARY KEY (CustomerID),
    CONSTRAINT UQ_Customers_UserID UNIQUE (UserID),
    CONSTRAINT FK_Customers_Users FOREIGN KEY (UserID) REFERENCES dbo.Users(UserID),
    CONSTRAINT CK_Customers_ActiveRentalLimit CHECK (ActiveRentalLimit BETWEEN 1 AND 10)
);
GO

CREATE TABLE dbo.Staff (
    StaffID INT IDENTITY(1,1) NOT NULL,
    UserID INT NOT NULL,
    Position NVARCHAR(60) NOT NULL,
    CONSTRAINT PK_Staff PRIMARY KEY (StaffID),
    CONSTRAINT UQ_Staff_UserID UNIQUE (UserID),
    CONSTRAINT FK_Staff_Users FOREIGN KEY (UserID) REFERENCES dbo.Users(UserID),
    CONSTRAINT CK_Staff_Position CHECK (LEN(LTRIM(RTRIM(Position))) >= 2)
);
GO

CREATE TABLE dbo.Categories (
    CategoryID INT IDENTITY(1,1) NOT NULL,
    CategoryName NVARCHAR(80) NOT NULL,
    Description NVARCHAR(255) NULL,
    CONSTRAINT PK_Categories PRIMARY KEY (CategoryID),
    CONSTRAINT UQ_Categories_CategoryName UNIQUE (CategoryName),
    CONSTRAINT CK_Categories_Name CHECK (LEN(LTRIM(RTRIM(CategoryName))) >= 2)
);
GO

CREATE TABLE dbo.PricingPolicies (
    PolicyID INT IDENTITY(1,1) NOT NULL,
    PolicyName NVARCHAR(80) NOT NULL,
    DailyRate DECIMAL(12,2) NOT NULL,
    DepositAmount DECIMAL(12,2) NOT NULL CONSTRAINT DF_Pricing_Deposit DEFAULT 0,
    LateFeePerDay DECIMAL(12,2) NOT NULL CONSTRAINT DF_Pricing_LateFee DEFAULT 0,
    CONSTRAINT PK_PricingPolicies PRIMARY KEY (PolicyID),
    CONSTRAINT UQ_PricingPolicies_PolicyName UNIQUE (PolicyName),
    CONSTRAINT CK_Pricing_DailyRate CHECK (DailyRate > 0),
    CONSTRAINT CK_Pricing_Deposit CHECK (DepositAmount >= 0),
    CONSTRAINT CK_Pricing_LateFee CHECK (LateFeePerDay >= 0)
);
GO

CREATE TABLE dbo.Costumes (
    CostumeID INT IDENTITY(1,1) NOT NULL,
    CostumeName NVARCHAR(120) NOT NULL,
    CharacterName NVARCHAR(120) NOT NULL,
    Theme NVARCHAR(100) NOT NULL,
    CategoryID INT NOT NULL,
    PolicyID INT NOT NULL,
    Description NVARCHAR(500) NULL,
    CONSTRAINT PK_Costumes PRIMARY KEY (CostumeID),
    CONSTRAINT FK_Costumes_Categories FOREIGN KEY (CategoryID) REFERENCES dbo.Categories(CategoryID),
    CONSTRAINT FK_Costumes_PricingPolicies FOREIGN KEY (PolicyID) REFERENCES dbo.PricingPolicies(PolicyID),
    CONSTRAINT CK_Costumes_Name CHECK (LEN(LTRIM(RTRIM(CostumeName))) >= 2),
    CONSTRAINT CK_Costumes_Character CHECK (LEN(LTRIM(RTRIM(CharacterName))) >= 2),
    CONSTRAINT CK_Costumes_Theme CHECK (LEN(LTRIM(RTRIM(Theme))) >= 2)
);
GO

CREATE TABLE dbo.CostumeVariants (
    VariantID INT IDENTITY(1,1) NOT NULL,
    CostumeID INT NOT NULL,
    SizeCode VARCHAR(10) NOT NULL,
    Color NVARCHAR(50) NULL,
    ConditionStatus VARCHAR(20) NOT NULL CONSTRAINT DF_Variants_Condition DEFAULT 'Good',
    AvailabilityStatus VARCHAR(20) NOT NULL CONSTRAINT DF_Variants_Availability DEFAULT 'Available',
    CONSTRAINT PK_CostumeVariants PRIMARY KEY (VariantID),
    CONSTRAINT FK_CostumeVariants_Costumes FOREIGN KEY (CostumeID) REFERENCES dbo.Costumes(CostumeID),
    CONSTRAINT CK_Variants_Size CHECK (SizeCode IN ('XS','S','M','L','XL','XXL','Free')),
    CONSTRAINT CK_Variants_Condition CHECK (ConditionStatus IN ('New','Good','Worn','Damaged')),
    CONSTRAINT CK_Variants_Availability CHECK (AvailabilityStatus IN ('Available','Reserved','Rented','Maintenance','Retired'))
);
GO

CREATE TABLE dbo.RentalOrders (
    OrderID INT IDENTITY(1,1) NOT NULL,
    CustomerID INT NOT NULL,
    StaffID INT NULL,
    OrderDate DATETIME2(0) NOT NULL CONSTRAINT DF_RentalOrders_OrderDate DEFAULT SYSDATETIME(),
    Status VARCHAR(20) NOT NULL CONSTRAINT DF_RentalOrders_Status DEFAULT 'Reserved',
    ExpectedReturnDate DATE NOT NULL,
    ActualReturnDate DATE NULL,
    CONSTRAINT PK_RentalOrders PRIMARY KEY (OrderID),
    CONSTRAINT FK_RentalOrders_Customers FOREIGN KEY (CustomerID) REFERENCES dbo.Customers(CustomerID),
    CONSTRAINT FK_RentalOrders_Staff FOREIGN KEY (StaffID) REFERENCES dbo.Staff(StaffID),
    CONSTRAINT CK_RentalOrders_Status CHECK (Status IN ('Reserved','CheckedOut','Returned','Cancelled','Overdue')),
    CONSTRAINT CK_RentalOrders_ExpectedDate CHECK (ExpectedReturnDate >= CONVERT(DATE, OrderDate)),
    CONSTRAINT CK_RentalOrders_ActualDate CHECK (ActualReturnDate IS NULL OR ActualReturnDate >= CONVERT(DATE, OrderDate)),
    CONSTRAINT CK_RentalOrders_ReturnState CHECK (
        (Status = 'Returned' AND ActualReturnDate IS NOT NULL)
        OR (Status <> 'Returned' AND ActualReturnDate IS NULL)
    )
);
GO

CREATE TABLE dbo.RentalOrderDetails (
    DetailID INT IDENTITY(1,1) NOT NULL,
    OrderID INT NOT NULL,
    VariantID INT NOT NULL,
    RentalStartDate DATE NOT NULL,
    RentalEndDate DATE NOT NULL,
    DailyRate DECIMAL(12,2) NOT NULL,
    DepositAmount DECIMAL(12,2) NOT NULL CONSTRAINT DF_RentalDetails_Deposit DEFAULT 0,
    LateFeePerDay DECIMAL(12,2) NOT NULL CONSTRAINT DF_RentalDetails_LateFee DEFAULT 0,
    LineTotal AS (
        CONVERT(DECIMAL(19,2), DATEDIFF(DAY, RentalStartDate, RentalEndDate)) * DailyRate
        + DepositAmount
    ) PERSISTED,
    CONSTRAINT PK_RentalOrderDetails PRIMARY KEY (DetailID),
    CONSTRAINT UQ_RentalOrderDetails_OrderVariant UNIQUE (OrderID, VariantID),
    CONSTRAINT FK_RentalDetails_Orders FOREIGN KEY (OrderID) REFERENCES dbo.RentalOrders(OrderID),
    CONSTRAINT FK_RentalDetails_Variants FOREIGN KEY (VariantID) REFERENCES dbo.CostumeVariants(VariantID),
    CONSTRAINT CK_RentalDetails_Date CHECK (RentalStartDate < RentalEndDate),
    CONSTRAINT CK_RentalDetails_Rate CHECK (DailyRate > 0),
    CONSTRAINT CK_RentalDetails_Deposit CHECK (DepositAmount >= 0),
    CONSTRAINT CK_RentalDetails_LateFee CHECK (LateFeePerDay >= 0)
);
GO

CREATE TABLE dbo.Payments (
    PaymentID INT IDENTITY(1,1) NOT NULL,
    OrderID INT NOT NULL,
    PaymentDate DATETIME2(0) NOT NULL CONSTRAINT DF_Payments_PaymentDate DEFAULT SYSDATETIME(),
    Amount DECIMAL(12,2) NOT NULL,
    PaymentMethod VARCHAR(30) NOT NULL,
    PaymentStatus VARCHAR(20) NOT NULL CONSTRAINT DF_Payments_Status DEFAULT 'Pending',
    PaymentType VARCHAR(20) NOT NULL CONSTRAINT DF_Payments_Type DEFAULT 'Rental',
    CONSTRAINT PK_Payments PRIMARY KEY (PaymentID),
    CONSTRAINT FK_Payments_Orders FOREIGN KEY (OrderID) REFERENCES dbo.RentalOrders(OrderID),
    CONSTRAINT CK_Payments_Amount CHECK (Amount > 0),
    CONSTRAINT CK_Payments_Method CHECK (PaymentMethod IN ('Cash','Card','BankTransfer','EWallet')),
    CONSTRAINT CK_Payments_Status CHECK (PaymentStatus IN ('Pending','Paid','Refunded','Failed')),
    CONSTRAINT CK_Payments_Type CHECK (PaymentType IN ('Rental','LateFee','Refund','DepositAdjustment'))
);
GO

CREATE TABLE dbo.MaintenanceRecords (
    MaintenanceID INT IDENTITY(1,1) NOT NULL,
    VariantID INT NOT NULL,
    StaffID INT NULL,
    StartDate DATE NOT NULL,
    EndDate DATE NULL,
    IssueDescription NVARCHAR(255) NOT NULL,
    ActionTaken NVARCHAR(255) NULL,
    Cost DECIMAL(12,2) NOT NULL CONSTRAINT DF_Maintenance_Cost DEFAULT 0,
    Status VARCHAR(20) NOT NULL CONSTRAINT DF_Maintenance_Status DEFAULT 'Open',
    CONSTRAINT PK_MaintenanceRecords PRIMARY KEY (MaintenanceID),
    CONSTRAINT FK_Maintenance_Variants FOREIGN KEY (VariantID) REFERENCES dbo.CostumeVariants(VariantID),
    CONSTRAINT FK_Maintenance_Staff FOREIGN KEY (StaffID) REFERENCES dbo.Staff(StaffID),
    CONSTRAINT CK_Maintenance_Description CHECK (LEN(LTRIM(RTRIM(IssueDescription))) >= 3),
    CONSTRAINT CK_Maintenance_Cost CHECK (Cost >= 0),
    CONSTRAINT CK_Maintenance_Status CHECK (Status IN ('Open','InProgress','Closed')),
    CONSTRAINT CK_Maintenance_StateDates CHECK (
        (Status IN ('Open','InProgress') AND EndDate IS NULL)
        OR (Status = 'Closed' AND EndDate IS NOT NULL AND EndDate >= StartDate)
    )
);
GO

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT INTO dbo.Users (FullName, Email, Phone, Role, CreatedAt) VALUES
    (N'Nguyen Dinh Chuong', 'chuong.group3@example.com', '0900000001', 'Admin', '2026-04-01T08:00:00'),
    (N'Mai Tran', 'mai.customer@example.com', '0900000002', 'Customer', '2026-04-01T08:05:00'),
    (N'An Pham', 'an.customer@example.com', '0900000003', 'Customer', '2026-04-01T08:10:00'),
    (N'Linh Le', 'linh.staff@example.com', '0900000004', 'Staff', '2026-04-01T08:15:00'),
    (N'Khoa Do', 'khoa.staff@example.com', '0900000005', 'Staff', '2026-04-01T08:20:00'),
    (N'Hoa Nguyen', 'hoa.customer@example.com', '0900000006', 'Customer', '2026-04-01T08:25:00'),
    (N'Tuan Vo', 'tuan.staff@example.com', '0900000007', 'Staff', '2026-04-01T08:30:00');

    INSERT INTO dbo.Customers (UserID, Address, ActiveRentalLimit) VALUES
    (2, N'District 9, Ho Chi Minh City', 3),
    (3, N'Thu Duc City, Ho Chi Minh City', 3),
    (6, N'Binh Thanh District, Ho Chi Minh City', 2);

    INSERT INTO dbo.Staff (UserID, Position) VALUES
    (4, N'Rental Staff'),
    (5, N'Maintenance Staff'),
    (7, N'Shop Manager');

    INSERT INTO dbo.Categories (CategoryName, Description) VALUES
    (N'Anime', N'Costumes inspired by anime characters'),
    (N'Game', N'Costumes inspired by game characters'),
    (N'Movie', N'Costumes inspired by movie characters'),
    (N'Accessory', N'Cosplay accessories and props');

    INSERT INTO dbo.PricingPolicies (PolicyName, DailyRate, DepositAmount, LateFeePerDay) VALUES
    (N'Standard', 120000, 300000, 50000),
    (N'Premium', 250000, 600000, 100000),
    (N'Accessory Set', 70000, 150000, 30000),
    (N'Deluxe Armor', 350000, 900000, 150000);

    INSERT INTO dbo.Costumes (CostumeName, CharacterName, Theme, CategoryID, PolicyID, Description) VALUES
    (N'Naruto Hokage Cloak', N'Naruto Uzumaki', N'Naruto', 1, 1, N'Orange-black cloak with headband'),
    (N'Akatsuki Cloak', N'Itachi Uchiha', N'Naruto', 1, 1, N'Black cloak with red cloud pattern'),
    (N'Frieren Mage Outfit', N'Frieren', N'Frieren: Beyond Journey''s End', 1, 2, N'White mage outfit with accessories'),
    (N'Link Champion Tunic', N'Link', N'Legend of Zelda', 2, 2, N'Blue tunic and belt set'),
    (N'Darth Vader Armor', N'Darth Vader', N'Star Wars', 3, 4, N'Helmet, cape and armor set');

    INSERT INTO dbo.CostumeVariants (CostumeID, SizeCode, Color, ConditionStatus, AvailabilityStatus) VALUES
    (1, 'M', N'Orange', 'Good', 'Available'),
    (1, 'L', N'Orange', 'Good', 'Rented'),
    (2, 'Free', N'Black', 'Worn', 'Available'),
    (3, 'S', N'White', 'New', 'Available'),
    (4, 'M', N'Blue', 'Good', 'Maintenance'),
    (5, 'L', N'Black', 'Good', 'Available'),
    (3, 'M', N'White', 'Good', 'Reserved');

    INSERT INTO dbo.RentalOrders (CustomerID, StaffID, OrderDate, Status, ExpectedReturnDate, ActualReturnDate) VALUES
    (1, 1, '2026-05-20T09:00:00', 'CheckedOut', '2026-05-24', NULL),
    (2, 1, '2026-05-12T10:30:00', 'Returned', '2026-05-15', '2026-05-16'),
    (3, 3, '2026-05-25T14:00:00', 'Reserved', '2026-05-29', NULL),
    (1, 3, '2026-04-15T08:45:00', 'Returned', '2026-04-18', '2026-04-18'),
    (2, NULL, '2026-06-01T11:20:00', 'Cancelled', '2026-06-05', NULL);

    INSERT INTO dbo.RentalOrderDetails
        (OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay)
    VALUES
    (1, 2, '2026-05-20', '2026-05-24', 120000, 300000, 50000),
    (2, 3, '2026-05-12', '2026-05-15', 120000, 300000, 50000),
    (3, 7, '2026-05-25', '2026-05-29', 250000, 600000, 100000),
    (4, 6, '2026-04-15', '2026-04-18', 350000, 900000, 150000),
    (5, 1, '2026-06-01', '2026-06-05', 120000, 300000, 50000);

    INSERT INTO dbo.Payments
        (OrderID, PaymentDate, Amount, PaymentMethod, PaymentStatus, PaymentType)
    VALUES
    (1, '2026-05-20T09:05:00', 780000, 'EWallet', 'Paid', 'Rental'),
    (2, '2026-05-12T10:40:00', 660000, 'Cash', 'Paid', 'Rental'),
    (2, '2026-05-16T17:00:00', 50000, 'Cash', 'Paid', 'LateFee'),
    (3, '2026-05-25T14:10:00', 1600000, 'BankTransfer', 'Pending', 'Rental'),
    (4, '2026-04-15T09:00:00', 1950000, 'Card', 'Paid', 'Rental'),
    (5, '2026-06-01T11:25:00', 780000, 'EWallet', 'Failed', 'Rental');

    INSERT INTO dbo.MaintenanceRecords
        (VariantID, StaffID, StartDate, EndDate, IssueDescription, ActionTaken, Cost, Status)
    VALUES
    (5, 2, '2026-05-18', NULL, N'Broken belt buckle', N'Waiting for replacement part', 0, 'InProgress'),
    (3, 2, '2026-04-20', '2026-04-21', N'Small stain on cloak', N'Cleaned and inspected', 50000, 'Closed'),
    (6, 2, '2026-04-19', '2026-04-20', N'Helmet strap check', N'Repaired strap', 80000, 'Closed');

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS;
GO
