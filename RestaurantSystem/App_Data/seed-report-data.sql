-- ============================================================================
--  seed-report-data.sql
--
--  Demo data for the admin sales reports (Daily / Monthly / Top Selling).
--
--  WHY THIS EXISTS
--  The report pages showed 0 because the database held almost no COMPLETED
--  orders (only 2026-09-10 and 2026-11-27), while the reports default to
--  "today" / "this month". The report queries are correct - this script gives
--  them a realistic four-month history to calculate from.
--
--  SAFETY
--  * Idempotent: does nothing if SEED- rows already exist.
--  * Transactional: any error rolls everything back.
--  * Does NOT touch existing orders and does NOT modify product stock
--    (stock reflects current inventory, not historical sales).
--  * Prices are read from Products at run time; totals use the same rules as
--    the application (Pricing.Calculate):
--        service charge = 10 % of subtotal, DINE-IN only
--        tax            = 6 % of (subtotal + service charge)
--        delivery fee   = RM 5.00, DELIVERY only
--
--  Run with:
--    sqlcmd -S "(localdb)\MSSQLLocalDB" -d RestaurantSystemDB -i seed-report-data.sql -b
-- ============================================================================

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF EXISTS (SELECT 1 FROM Payments WHERE Reference LIKE 'SEED-%')
BEGIN
    PRINT 'Seed data already present - nothing to do.';
    RETURN;
END

BEGIN TRANSACTION;

-- ---------------------------------------------------------------------------
-- Order headers: 80 orders spread over the last 120 days, biased to recent
-- weeks, with lunch / dinner times.
-- ---------------------------------------------------------------------------
CREATE TABLE #Orders (Seq int IDENTITY(1,1) PRIMARY KEY, OrderDate datetime, DiningOption nvarchar(20), TableId int, UserId int, PaymentMethod nvarchar(30));

;WITH N AS (SELECT TOP (80) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i FROM sys.all_objects)
INSERT INTO #Orders (OrderDate, DiningOption, TableId, UserId, PaymentMethod)
SELECT
    DATEADD(minute,
            CASE (i % 3) WHEN 0 THEN 720 WHEN 1 THEN 1140 ELSE 1200 END + (i * 7) % 55,
            CAST(DATEADD(day, -((i * 37) % 120), CAST(CAST(GETDATE() AS date) AS datetime)) AS datetime)),
    CASE WHEN (i % 10) < 5 THEN 'DineIn' WHEN (i % 10) < 8 THEN 'Takeaway' ELSE 'Delivery' END,
    CASE WHEN (i % 10) < 5 THEN 15 + (i % 10) ELSE NULL END,
    CASE i % 3 WHEN 0 THEN 14 WHEN 1 THEN 16 ELSE 20 END,
    CASE i % 3 WHEN 0 THEN 'Cash' WHEN 1 THEN 'Card' ELSE 'EWallet' END
FROM N;

-- ---------------------------------------------------------------------------
-- Order lines: 1-4 dishes per order, weighted so a few dishes outsell the rest.
-- ---------------------------------------------------------------------------
CREATE TABLE #Lines (OrderSeq int NULL, Idx int NOT NULL, ProductId int NOT NULL, Quantity int NOT NULL, Note nvarchar(200) NULL);

;WITH Nums AS (SELECT TOP (4) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n FROM sys.all_objects)
INSERT INTO #Lines (OrderSeq, Idx, ProductId, Quantity, Note)
SELECT
    o.Seq,
    n.n,
    CASE (o.Seq * 7 + n.n * 13) % 10
        WHEN 0 THEN 48 WHEN 1 THEN 46 WHEN 2 THEN 55 WHEN 3 THEN 49 WHEN 4 THEN 47
        WHEN 5 THEN 23 WHEN 6 THEN 61 WHEN 7 THEN 64 WHEN 8 THEN 75 ELSE 72
    END,
    1 + ((o.Seq + n.n) % 3),
    CASE WHEN (o.Seq % 11) = 0 AND n.n = 1 THEN N'Less spicy, please' ELSE NULL END
FROM #Orders o
CROSS JOIN Nums n
WHERE n.n <= 1 + (o.Seq % 4);   -- 1..4 lines per order

-- ---------------------------------------------------------------------------
-- Insert orders one by one so OrderId can be captured.
-- ---------------------------------------------------------------------------
DECLARE @Seq int = 1, @Max int = (SELECT MAX(Seq) FROM #Orders);
DECLARE @OrderDate datetime, @DiningOption nvarchar(20), @TableId int, @UserId int, @PaymentMethod nvarchar(30);
DECLARE @OrderId int, @Subtotal decimal(18,2), @Service decimal(18,2), @Tax decimal(18,2), @Delivery decimal(18,2), @Total decimal(18,2);

WHILE @Seq <= @Max
BEGIN
    SELECT @OrderDate = OrderDate, @DiningOption = DiningOption, @TableId = TableId,
           @UserId = UserId, @PaymentMethod = PaymentMethod
    FROM #Orders WHERE Seq = @Seq;

    SELECT @Subtotal = ISNULL(SUM(l.Quantity * p.Price), 0)
    FROM #Lines l JOIN Products p ON p.ProductId = l.ProductId
    WHERE l.OrderSeq = @Seq;

    SET @Service  = CASE WHEN @DiningOption = 'DineIn' THEN ROUND(@Subtotal * 0.10, 2, 1) ELSE 0 END;
    SET @Tax      = ROUND((@Subtotal + @Service) * 0.06, 2, 1);
    SET @Delivery = CASE WHEN @DiningOption = 'Delivery' THEN 5.00 ELSE 0 END;
    SET @Total    = @Subtotal + @Service + @Tax + @Delivery;

    INSERT INTO Orders (UserId, TableId, OrderDate, TotalAmount, OrderStatus, DiningOption, PaymentMethod,
                        DeliveryAddress, SubtotalAmount, ServiceCharge, TaxAmount, DeliveryFee, DiscountAmount, StatusUpdatedDate)
    VALUES (@UserId, @TableId, @OrderDate, @Total, 'COMPLETED', @DiningOption, @PaymentMethod,
            CASE WHEN @DiningOption = 'Delivery' THEN N'18 Emerald Walk, Kuala Lumpur 50450' ELSE NULL END,
            @Subtotal, @Service, @Tax, @Delivery, 0, DATEADD(minute, 35, @OrderDate));

    SET @OrderId = CAST(SCOPE_IDENTITY() AS int);

    INSERT INTO OrderDetails (OrderId, ProductId, Quantity, PriceAtOrder, SpecialInstructions)
    SELECT @OrderId, l.ProductId, l.Quantity, p.Price, l.Note
    FROM #Lines l JOIN Products p ON p.ProductId = l.ProductId
    WHERE l.OrderSeq = @Seq;

    INSERT INTO Payments (OrderId, Method, Amount, Status, Reference, CreatedDate, PaidDate)
    VALUES (@OrderId, @PaymentMethod, @Total, 'PAID',
            'SEED-' + CAST(@OrderId AS nvarchar(20)), @OrderDate, @OrderDate);

    SET @Seq += 1;
END

DROP TABLE #Lines;
DROP TABLE #Orders;

COMMIT TRANSACTION;

-- ---------------------------------------------------------------------------
-- Report what was created
-- ---------------------------------------------------------------------------
PRINT '--- Seed complete ---';

SELECT
    (SELECT COUNT(*) FROM Orders WHERE OrderStatus = 'COMPLETED')                             AS CompletedOrders,
    (SELECT COUNT(DISTINCT CAST(OrderDate AS date)) FROM Orders WHERE OrderStatus = 'COMPLETED') AS DaysWithSales,
    (SELECT ISNULL(SUM(TotalAmount), 0) FROM Orders WHERE OrderStatus = 'COMPLETED')           AS TotalRevenue;

-- Sanity check: every order must agree with its own breakdown
SELECT COUNT(*) AS OrdersWithBadTotals
FROM Orders
WHERE ABS((SubtotalAmount + ServiceCharge + TaxAmount + DeliveryFee - DiscountAmount) - TotalAmount) > 0.01;
