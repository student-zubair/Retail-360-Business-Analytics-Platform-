

-- =======================================================================================================================================================================
--                                                Converting datatype of billdate_timestamp and customer_id in customer and order
-- =======================================================================================================================================================================

EXEC sp_help 'orders'--------------checking date whether it is imported as varchar or not

ALTER TABLE Orders---------------------Creating a temporary column
ADD Clean_Bill_DateTime datetime2(0);

UPDATE Orders-------------------------------- updating the table with correct date because some are in dmy and some are in mdy
SET Clean_Bill_DateTime =
    CASE
        WHEN CHARINDEX('-', Bill_date_timestamp) > 0 
             THEN TRY_CONVERT(datetime2, Bill_date_timestamp, 105)
        WHEN CHARINDEX('/', Bill_date_timestamp) > 0 
             THEN TRY_CONVERT(datetime2, Bill_date_timestamp, 101)
        ELSE NULL
    END;


	
    SELECT Bill_date_timestamp, Clean_Bill_Datetime------------------------------------- checking executed properly or not--------
FROM Orders
WHERE Clean_Bill_Datetime IS NULL;


select top 10 Bill_date_timestamp,clean_bill_datetime from Orders----------------------------------checking exact match


ALTER TABLE Orders------------------------------------- replacing permanent with temporary
DROP COLUMN Bill_date_timestamp;


EXEC sp_rename 'Orders.Clean_Bill_DateTime', 'Bill_date_timestamp', 'COLUMN';-------------------renaming temporary

-- =======================================================================================================================================================================
--                                                Converting datatype of customer_id in customer and order
-- =======================================================================================================================================================================
-------------------------------------------------------orders-------------------------------------------------------------------
--  Add a temporary column with correct type
ALTER TABLE orders ADD new_Customer_id VARCHAR(255);

--  Copy values properly converted to text
UPDATE Orders
SET new_Customer_id = cast(CAST(Customer_id AS decimal(20,0))as varchar(255));

-- Drop old column and rename new one
ALTER TABLE orders DROP COLUMN Customer_id;
EXEC sp_rename 'orders.new_Customer_id', 'Customer_id', 'COLUMN';

-------------------------------------------------------------------------Customers-----------------------------------------------


select * from Orders
--  Add a temporary column with correct type
ALTER TABLE customers ADD new_Customer_id VARCHAR(255);

--  Copy values properly converted to text
UPDATE Customers
SET new_Customer_id = cast(CAST(Custid AS decimal(20,0))as varchar(255));

-- Drop old column and rename new one
ALTER TABLE customers DROP COLUMN Custid;
EXEC sp_rename 'customers.new_Customer_id', 'Custid', 'COLUMN';


-- =======================================================================================================================================================================
--                                                Replacing #N/A Category into others in productinfo
-- =======================================================================================================================================================================
update Products_Info
set Category = 'others'
where Category = '#N/A' or Category is null



-- =======================================================================================================================================================================
--                                                  deleting duplicate row in storeinfo
-- =======================================================================================================================================================================


select * from Stores_info   ----checking duplicate
where StoreID='st410'
----------------------------------------------------------------
select * from Stores_info
----------------------------------------------------------
with cte as -------deleting duplicate
(
select *,ROW_NUMBER() over(partition by seller_city,seller_state,Region order by storeid) as rn
from Stores_info
)
delete from cte 
where rn>1

-- =======================================================================================================================================================================
--                                                 Solving Cumulative Quantity issue  (ex order_id- 'ca3625898fbd48669d50701aba51cd5f')
-- ======================================================================================================================================================================


;with quan as 
(
	select *,
	ROW_NUMBER() over(partition by customer_id,order_id,product_id order by quantity desc) as ranks
	from Orders
) select Customer_id,order_id,product_id,Channel,Delivered_storeId,bill_date_timestamp,Quantity,Cost_Per_Unit,MRP,Discount,Total_Amount
into orders_new from quan
where ranks = 1





-- =======================================================================================================================================================================
                      /*-----------Checking for discount applied whether it on cost price or total bill*/
-- =======================================================================================================================================================================


SELECT 
    customer_id,
    SUM((MRP - Discount) * Quantity) AS net_mrp,
    SUM([Total_Amount]) AS total_amount,
    ROUND(SUM((MRP - Discount) * Quantity), 2) - ROUND(SUM(Total_Amount), 2) AS difference
FROM orders_new
GROUP BY customer_id
HAVING ROUND(SUM((MRP - Discount) * Quantity), 2) <> ROUND(SUM(Total_Amount), 2);



-- =======================================================================================================================================================================
                      /*-----------If there is date variation in orderid then replace by min date and if variation in storeid where channel is instore then 
                                                          replace by max storeid i.e whose count is more */
-- =======================================================================================================================================================================

----------------Uniformity in store_id


;with most_frequent as
(
	select 
		order_id,
		delivered_storeid
	from (
		select 
			order_id,
			delivered_storeid,
			count(*) as store_count,
			ROW_NUMBER() over(partition by order_id order by count(*) desc) as rn
		from orders_new
		where channel = 'Instore'
		group by order_id,delivered_storeid
	) ranked
	where rn = 1
)
update o
set delivered_storeid = m.delivered_storeid
		from orders_new as o
		join most_frequent as m
		on m.order_id = o.order_id
		where o.Channel = 'instore'
		and o.Delivered_storeId <> m.Delivered_storeId

-------------Uniformity in Date

;with MinBillDate as
(
	select 
		order_id,
		min(bill_date_timestamp) as MinBillDate 
	from orders_new
	group by order_id
)
update o
set bill_date_timestamp = b.minbilldate
	from orders_new as o
	join MinBillDate as b
	on o.order_id = b.order_id
	where o.bill_date_timestamp <> b.MinBillDate



-- =======================================================================================================================================================================
--                                                   Setting each channel in different column
-- =======================================================================================================================================================================

with pay as 
(
	SELECT 
	    order_id,
	    SUM(CASE WHEN payment_type = 'Credit_card' THEN payment_value ELSE 0 END) AS Credit_Card,
	    SUM(CASE WHEN payment_type = 'UPI/Cash' THEN payment_value ELSE 0 END) AS UPI_Cash,
	    SUM(CASE WHEN payment_type = 'voucher' THEN payment_value ELSE 0 END) AS Voucher,
	    SUM(CASE WHEN payment_type = 'debit_card' THEN payment_value ELSE 0 END) AS Debit_Card
	FROM OrdersPayments
	GROUP BY order_id
)
select *,(Credit_Card+UPI_Cash+Voucher+Debit_Card) as payment_value into OrderPayments_N from pay
group by order_id,Credit_Card,UPI_Cash,Voucher,Debit_Card


-- =======================================================================================================================================================================
--                                                   Check for orders where total payment <> total order amount
-- =======================================================================================================================================================================



;with ak as (
select distinct o.order_id,max(Total_Amount) as bill,sum(payment_value) as paid,abs(round(max(Total_Amount),2)-round(sum(payment_value),2)) as diff
from orders_new as o
inner join OrdersPayments as p
on o.order_id = p.order_id
where Total_Amount <> payment_value
group by o.order_id
),filterd as( select * from ak
where diff >1
) select sum(bill)*2 as b,SUM(paid) as p
from filterd

---==================================================================================================================================================================
----Checking dates and cleaning where bill_date_timestamp < '2021-09-01' or bill_date_timestamp > '2023-12-31'
----=================================================================================================================================================================

--------Checking 
select *
from orders
where bill_date_timestamp < '2021-09-01'
or bill_date_timestamp > '2023-12-31'

----Deleting
delete from orders_new
where order_id in (select order_id
from orders_new
where bill_date_timestamp < '2021-09-01'
or bill_date_timestamp > '2023-12-31')



---==================================================================================================================================================================
----														Single order id has more than one customer 
----============================================================================================================================================



----------------------Checking---------------------------------------------------

select order_id,count(distinct Customer_id) as unique_customers,count(*) as total_rows
from orders_new
group by order_id
having count(distinct Customer_id)>1
--------------------------- since it has only 5 inconsistency so check them manually
select *
from orders_new
where order_id = '001ab0a7578dd66cd4b0a71f5b6e1e41'
select *
from orders_new
where order_id = '001d8f0e34a38c37f7dba2a37d4eba8b'
select *
from orders_new
where order_id = '003324c70b19a16798817b2b3640e721'
select *
from orders_new
where order_id = '003f201cdd39cdd59b6447cff2195456'
select *
from orders_new
where order_id = '005d9a5423d47281ac463a968b3936fb'

------------------------------------------------------------------------------------deleting---------------------
delete from orders_new
where order_id='001ab0a7578dd66cd4b0a71f5b6e1e41'
and Customer_id='7041824811'

delete from orders_new
where order_id='001d8f0e34a38c37f7dba2a37d4eba8b'
and Customer_id='1687730899'

delete from orders_new
where order_id='003324c70b19a16798817b2b3640e721'
and Customer_id='2095414187'

delete from orders_new
where order_id='003f201cdd39cdd59b6447cff2195456'
and Customer_id='8409877817'

delete from orders_new
where order_id='005d9a5423d47281ac463a968b3936fb'
and Customer_id='2820963182'

/*--------------------------------------------------------=============================================================================================================
==========================================================================================================================================================================
													Customer 360 view
===========================================================================================================================================================================
=============================================================================================================================================================================
*/

DROP TABLE IF EXISTS Customer_360;
GO
;with DayType as 
(
select 
	c.Custid as customer_id,
	customer_city,
	customer_state,
	Gender,
	o.order_id,
	o.product_id,
	Category,
	Channel,
	Delivered_storeId,
	bill_date_timestamp,
	Quantity,
	Cost_Per_Unit,
	MRP,
	Discount,
	Total_Amount,
	Credit_Card,
	UPI_Cash,
	Voucher,
	Debit_Card,
	payment_value, 
	Customer_Satisfaction_Score,
	DATENAME(WEEKDAY,o.Bill_date_timestamp) as dayname,
		case 
		    when DATEPART(WEEKDAY,o.Bill_date_timestamp) in(1,7)
		    then 'weekend'
		    else 'weekday'
		    end as day_type
from Customers as c
inner join orders_new as o
on c.Custid = o.Customer_id
inner join OrderPayments_N as n
on o.order_id=n.order_id
inner join OrdersReview_Rating as r
on o.order_id = r.order_id
inner join Products_Info as p 
on o.product_id = p.product_id
)

--------------------------Customers info----------------------------------------------

	select 
		d.customer_id,
		customer_city,
		customer_state,
		Gender,
		ch.preffered_channel,
	
		-------------------------RFM(Recency,Frequency,Monetry)----------------------------------------
	
		min(Bill_date_timestamp) as first_purchase,
		max(Bill_date_timestamp) as last_purchase,
		DATEDIFF(DAY,min(bill_date_timestamp),max(bill_date_timestamp)) as tenure,
		DATEDIFF(DD,max(bill_date_timestamp),(select max(Bill_date_timestamp)from orders_new)) as recency,
		count(distinct Bill_date_timestamp) as frequency,
		count(distinct order_id) as TotalOrders,

		--------------------------------------------RFM SCORE---------------------------------------------------------
		---------------------------------- RFM SCORES ----------------------------------

	-- Recency Score
	CASE 
		WHEN DATEDIFF(DD, max(bill_date_timestamp), (SELECT MAX(bill_date_timestamp) FROM orders_new)) <= 90 THEN 3
		WHEN DATEDIFF(DD, max(bill_date_timestamp), (SELECT MAX(bill_date_timestamp) FROM orders_new)) <= 270 THEN 2
		ELSE 1
	END AS recency_score,

	-- Frequency Score
	CASE
		WHEN COUNT(distinct order_id) >= 5 THEN 3
		WHEN COUNT(distinct order_id) >= 2 THEN 2
		ELSE 1
	END AS frequency_score,

	-- Monetary Score (based on revenue_generated)
	CASE
		WHEN SUM(Total_Amount) >= 500 THEN 3
		WHEN SUM(Total_Amount) >= 100 THEN 2
		ELSE 1
	END AS monetary_score,


	    ------------------------------------- RFM Segmentation Columns -------------------------------------

    -- FM Segment
    CASE 
        WHEN COUNT(distinct order_id) >= 5 AND SUM(Total_Amount) >= 500 THEN 'Platinum'
        WHEN (
                (   -- frequency = 3 AND monetary = 2
                    (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                          WHEN COUNT(distinct order_id) >= 2 THEN 2 
                          ELSE 1 END) = 3
                    AND
                    (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                          WHEN SUM(Total_Amount) >= 100 THEN 2 
                          ELSE 1 END) = 2
                )
                OR
                (   -- frequency = 2 AND monetary = 3
                    (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                          WHEN COUNT(distinct order_id) >= 2 THEN 2 
                          ELSE 1 END) = 2
                    AND
                    (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                          WHEN SUM(Total_Amount) >= 100 THEN 2 
                          ELSE 1 END) = 3
                )
            ) THEN 'Gold'
        WHEN (
                (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                      WHEN COUNT(distinct order_id) >= 2 THEN 2 
                      ELSE 1 END) = 2
                AND
                (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                      WHEN SUM(Total_Amount) >= 100 THEN 2 
                      ELSE 1 END) = 2
            )
            OR
            (
                (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                      WHEN COUNT(distinct order_id) >= 2 THEN 2 
                      ELSE 1 END) = 3
                OR
                (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                      WHEN SUM(Total_Amount) >= 100 THEN 2 
                      ELSE 1 END) = 3
            )
            THEN 'Silver'
        ELSE 'Standard'
    END AS FM_Segment,

    -- Recency Segment
    CASE 
        WHEN DATEDIFF(DD, max(bill_date_timestamp), (SELECT MAX(bill_date_timestamp) FROM orders_new)) <= 90 THEN 'Active'
        WHEN DATEDIFF(DD, max(bill_date_timestamp), (SELECT MAX(bill_date_timestamp) FROM orders_new)) <= 270 THEN 'At Risk'
        ELSE 'Churned'
    END AS Recency_Status,

    -- Combined RFM Segment
    (
        CASE 
            WHEN DATEDIFF(DD, max(bill_date_timestamp), (SELECT MAX(bill_date_timestamp) FROM orders_new)) <= 90 THEN 'Active'
            WHEN DATEDIFF(DD, max(bill_date_timestamp), (SELECT MAX(bill_date_timestamp) FROM orders_new)) <= 270 THEN 'At Risk'
            ELSE 'Churned'
        END
        + '_' +
        CASE 
            WHEN COUNT(distinct order_id) >= 5 AND SUM(Total_Amount) >= 500 THEN 'Platinum'
            WHEN (
                    (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                          WHEN COUNT(distinct order_id) >= 2 THEN 2 
                          ELSE 1 END) = 3
                    AND
                    (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                          WHEN SUM(Total_Amount) >= 100 THEN 2 
                          ELSE 1 END) = 2
                )
                OR
                (
                    (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                          WHEN COUNT(distinct order_id) >= 2 THEN 2 
                          ELSE 1 END) = 2
                    AND
                    (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                          WHEN SUM(Total_Amount) >= 100 THEN 2 
                          ELSE 1 END) = 3
                )
            THEN 'Gold'
            WHEN (
                    (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                          WHEN COUNT(distinct order_id) >= 2 THEN 2 
                          ELSE 1 END) = 2
                    AND
                    (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                          WHEN SUM(Total_Amount) >= 100 THEN 2 
                          ELSE 1 END) = 2
                )
                OR
                (
                    (CASE WHEN COUNT(distinct order_id) >= 5 THEN 3 
                          WHEN COUNT(distinct order_id) >= 2 THEN 2 
                          ELSE 1 END) = 3
                    OR
                    (CASE WHEN SUM(Total_Amount) >= 500 THEN 3 
                          WHEN SUM(Total_Amount) >= 100 THEN 2 
                          ELSE 1 END) = 3
                )
            THEN 'Silver'
            ELSE 'Standard'
        END
    ) AS RFM_Segment_Combined,

	-------------------------------------Customer segmentation--------------------------------
		case 
			when SUM(Total_Amount)< PERCENTILE_CONT(0.33) within group (order by SUM(Total_Amount)) over()
			then 'Silver(<0.33)'
			when SUM(Total_Amount) < PERCENTILE_CONT(0.66) within group (order by SUM(Total_Amount)) over()
			then 'Gold(<0.66)'
			else 'Premium(>0.66)'
			end as Customer_Standard,
		----------------------------------Discount metrics-----------------------------------------

		sum(Discount*Quantity) as Total_Discount,
		round(sum(MRP * Quantity),2) as Total_MRP,
	
		------------------------Payment Analysis----------------------------------------
		
		sum(UPI_Cash) as UPIcash,
		sum(Voucher) as voucher,
		sum(Credit_Card) as CreditCard,
		sum(Debit_Card) as DebitCard,
		count(UPI_Cash) as UPIcash_count,
		count(Voucher) as voucher_count,
		count(Credit_Card) as CreditCard_count,
		count(Debit_Card) as DebitCard_count,
		case
			when sum(UPI_Cash)>sum(Voucher) and sum(UPI_Cash)>sum(Credit_Card) and sum(UPI_Cash)> sum(Debit_Card)
			then 'UPI_Cash'
			when sum(Voucher)> sum(UPI_Cash)and sum(Voucher)> sum(Credit_Card) and sum(Voucher)> sum(Debit_Card)
			then 'Voucher'
			when sum(Credit_Card) > sum(UPI_Cash) and sum(Credit_Card) > sum(Voucher) and sum(Credit_Card) > sum(Debit_Card)
			then 'Credit_Card'
			when sum(Debit_Card) > sum(UPI_Cash) and sum(Debit_Card) > sum(Voucher) and sum(Debit_Card) > sum(Credit_Card)
			then 'Debit_Card'
			end as 'Preferred_Payment_Type',
		------------------------------------Product Metrics----------------------------------
		
		count(distinct product_id) total_product_purchased,
		sum(quantity) as Total_quantity,
		avg(quantity) as avg_quantity,
		count(distinct Category) as total_category_Purchased,
	
		------------------------------------Revenue & Profit--------------------------------
		round(SUM(Cost_Per_Unit *Quantity),2) as Total_Cost,
		SUM(Total_Amount) as revenue_generated,
		round(SUM(Total_Amount)-(SUM(Cost_Per_Unit *Quantity)),2)as profit,
		round((SUM(Total_Amount)-(SUM(Cost_Per_Unit *Quantity)))/SUM(Cost_Per_Unit *Quantity),2) as profit_percent,
		

		-----------------------------------Temporal Behaviour---------------------------------
		
		sum(case when day_type = 'weekend' then 1 else 0 end) as weekend_purchase,
		sum(case when day_type = 'weekday' then 1 else 0 end) as weekday_purchase,
		
		-----------------------------------Review and Rating----------------------
		
		round(AVG(Customer_Satisfaction_Score * 1.0),2) as AvgRating
		into Customer_360

	from DayType as d
	
	-------------------------------------------Preferred Channel--------------------------------
	
	inner join (select Customer_id,Channel AS preffered_channel
				from
				(
					select o.Customer_id,Channel,count(channel) as channel_count,ROW_NUMBER() over(partition by customer_id order by count(channel) desc) as rn
					from orders_new as o
					inner join OrdersPayments as n
					on o.order_id = n.order_id
					inner join OrdersReview_Rating as r
					on o.order_id = r.order_id
					group by o.Customer_id,Channel
				) x
					where rn = 1) as ch
	on d.customer_id = ch.Customer_id
	group by d.customer_id,customer_city,customer_state,Gender,preffered_channel             -----------where d.customer_id='1149825632'---------(for testing)
 

		 

/*--------------------------------------------------------=============================================================================================================
==========================================================================================================================================================================
														Order 360 view
===========================================================================================================================================================================
=============================================================================================================================================================================
*/
DROP TABLE IF EXISTS Order_360;
GO
select 
---------------------------------------Order Info-------------------------------
	o.order_id,
	channel,
	bill_date_timestamp,
	c.Custid,
	c.customer_city,
	c.customer_state,
	c.Gender,
	
	-----------------------Temporal Behaviour---------------------------------
		DATENAME(WEEKDAY,o.Bill_date_timestamp) as dayname,
		case 
		    when DATEPART(WEEKDAY,o.Bill_date_timestamp) in(1,7)
		    then 'weekend'
		    else 'weekday'
		    end as day_type,

			------------------------ Date Hierarchy ------------------------

    DATEPART(WEEK, o.bill_date_timestamp) AS bill_week,
    DATEPART(MONTH, o.bill_date_timestamp) AS bill_month,
    DATENAME(MONTH, o.bill_date_timestamp) AS bill_month_name,
    DATEPART(YEAR, o.bill_date_timestamp) AS bill_year,

	----------------------------Day Hierarchy----------------------------------

	case
		when DATEPART(HOUR,bill_date_timestamp) between 6 and 11
		then 'Morning'
		when DATEPART(HOUR,bill_date_timestamp) between 12 and 16
		then 'Afternoon'
		when DATEPART(HOUR,bill_date_timestamp) between 15 and 20
		then 'Evening'
		else 'Night'
		end as Day_part,
	------------------------Payment Analysis----------------------------------------
		
		sum(UPI_Cash) as UPIcash,
		sum(Voucher) as voucher,
		sum(Credit_Card) as CreditCard,
		sum(Debit_Card) as DebitCard,
		COUNT(CASE WHEN n.UPI_Cash > 0 THEN 1 END) AS UPIcash_count,
		COUNT(CASE WHEN n.Voucher > 0 THEN 1 END) AS Voucher_count,
		COUNT(CASE WHEN n.Credit_Card > 0 THEN 1 END) AS CreditCard_count,
		COUNT(CASE WHEN n.Debit_Card > 0 THEN 1 END) AS DebitCard_count,
		case
			when sum(UPI_Cash)>sum(Voucher) and sum(UPI_Cash)>sum(Credit_Card) and sum(UPI_Cash)> sum(Debit_Card)
			then 'UPI_Cash'
			when sum(Voucher)> sum(UPI_Cash)and sum(Voucher)> sum(Credit_Card) and sum(Voucher)> sum(Debit_Card)
			then 'Voucher'
			when sum(Credit_Card) > sum(UPI_Cash) and sum(Credit_Card) > sum(Voucher) and sum(Credit_Card) > sum(Debit_Card)
			then 'Credit_Card'
			when sum(Debit_Card) > sum(UPI_Cash) and sum(Debit_Card) > sum(Voucher) and sum(Debit_Card) > sum(Credit_Card)
			then 'Debit_Card'
			end as 'Preferred_Payment_Type',
	------------------------------------Product Metrics----------------------------------
		
		count(distinct o.product_id) Total_product_purchased,
		avg(quantity) as avg_product_quantity,
		count(distinct Category) as total_category_Purchased,
	
	----------------------------------Revenue and Profit------------------------

	sum(Cost_Per_Unit) as cost_price,
	sum(Quantity) as total_quantity,
	sum(Cost_Per_Unit * quantity) as Final_Cost,
	sum(Discount * Quantity) as total_discount,
	round(sum(MRP * Quantity),2) as Total_MRP,
	sum(o.Total_Amount) as revenue_generated,
	round(sum(o.Total_Amount)-sum(Cost_Per_Unit* Quantity),2) as profit,
	round((sum(o.Total_Amount)-sum(Cost_Per_Unit* Quantity))/sum(Cost_Per_Unit* Quantity),2) as profit_percent,
	CASE 
        WHEN (SUM(o.Total_Amount) - SUM(o.Cost_Per_Unit * o.Quantity)) < 0 THEN 'Loss-Making'
        ELSE 'Profitable'
    END AS Profitability_Status,
	CASE 
        WHEN ROUND(
                (SUM(o.Total_Amount) - SUM(o.Cost_Per_Unit * o.Quantity)) 
                / SUM(o.Cost_Per_Unit * o.Quantity), 2) < 5 THEN 'Low Margin'
        WHEN ROUND(
                (SUM(o.Total_Amount) - SUM(o.Cost_Per_Unit * o.Quantity)) 
                /SUM(o.Cost_Per_Unit * o.Quantity), 2)
				BETWEEN 5 AND 10 THEN 'Medium Margin'
        ELSE 'High Margin'
    END AS Margin_Band,

	    ------------------------  Average Basket Value(Average value per product) ------------------------

    ROUND(SUM(o.Total_Amount) / COUNT(DISTINCT o.product_id), 2) AS avg_basket_value,
	ROUND(SUM(o.Quantity) / COUNT(DISTINCT o.product_id), 2) AS avg_basket_size,

	-------------------------------------Order segmentation--------------------------------
		case 
			when SUM(o.Total_Amount)< PERCENTILE_CONT(0.33) within group (order by SUM(o.Total_Amount)) over()
			then 'Low(<0.33)'
			when SUM(o.Total_Amount) < PERCENTILE_CONT(0.66) within group (order by SUM(o.Total_Amount)) over()
			then 'Medium(<0.66)'
			else 'High(>0.66)'
			end as Spend_Segment,
-------------------------------------------------------------------------------------------------------------------------
	case 
		when sum(Discount) > 0 then 'Discounted_Order'
		else 'Normal_Order'
	end as order_type,
------------------------------------------------------------------------------------------------------------------------
round(AVG(Customer_Satisfaction_Score),2) as avg_review
Into Order_360
from orders_new as o
inner join OrderPayments_N as n
on o.order_id = n.order_id
inner join customers as c
on o.customer_id = c.Custid
inner join Products_Info as p
on o.product_id = p.product_id
inner join Stores_info as s
on o.Delivered_storeId = s.StoreID
inner join OrdersReview_Rating as r
on o.order_id = r.order_id
group by o.order_id,
	channel,o.bill_date_timestamp,c.Custid,
	c.customer_city,
	c.customer_state,
	c.Gender



	/*--------------------------------------------------------=============================================================================================================
==========================================================================================================================================================================
														Store 360 view
===========================================================================================================================================================================
=============================================================================================================================================================================
*/
DROP TABLE IF EXISTS Store_360;
GO
select 
	Storeid,
	seller_city,
	seller_state,
	Region,
	------------------------ Misc ------------------------
    COUNT(DISTINCT o.Customer_id) AS Customer_Count,
    ROUND(SUM(o.Total_Amount) / COUNT(DISTINCT o.Customer_id), 2) AS Avg_revenue_per_customer,
	------------------------ Order Volume & Revenue ------------------------
    COUNT(DISTINCT o.order_id) AS total_orders,
    SUM(o.Quantity) AS Total_quantity_sold,
    round(SUM(o.Total_Amount),2) AS Total_revenue,
    ROUND(AVG(o.Total_Amount), 2) AS Avg_order_value,

	------------------------ Payment Mix ------------------------
    round(SUM(n.UPI_Cash),2) AS Total_UPI_cash,
    SUM(n.Voucher) AS Total_voucher,
    round(SUM(n.Credit_Card),2) AS Total_credit_card,
    SUM(n.Debit_Card) AS total_debit_card,

    CASE 
        WHEN SUM(n.UPI_Cash) >= GREATEST(SUM(n.Voucher), SUM(n.Credit_Card), SUM(n.Debit_Card)) THEN 'UPI_Cash'
        WHEN SUM(n.Voucher) >= GREATEST(SUM(n.UPI_Cash), SUM(n.Credit_Card), SUM(n.Debit_Card)) THEN 'Voucher'
        WHEN SUM(n.Credit_Card) >= GREATEST(SUM(n.UPI_Cash), SUM(n.Voucher), SUM(n.Debit_Card)) THEN 'Credit_Card'
        ELSE 'Debit_Card'
    END AS preferred_payment_type,


	 ------------------------ Profitability ------------------------

    round(SUM(o.Cost_Per_Unit * o.Quantity),2) AS total_cost,
	round(sum(MRP * Quantity),2) as Total_MRP,
	sum(Discount*Quantity) as Total_Discount,
    ROUND(SUM(o.Total_Amount) - SUM(o.Cost_Per_Unit * o.Quantity), 2) AS total_profit,
    ROUND((SUM(o.Total_Amount) - SUM(o.Cost_Per_Unit * o.Quantity)) / SUM(o.Cost_Per_Unit * o.Quantity),2) AS profit_percent,   
    CASE 
        WHEN ROUND((SUM(o.Total_Amount) - SUM(o.Cost_Per_Unit * o.Quantity))/ SUM(o.Cost_Per_Unit * o.Quantity),2) < 5 
				THEN 'Low Margin'
        WHEN ROUND((SUM(o.Total_Amount) - SUM(o.Cost_Per_Unit * o.Quantity))/SUM(o.Cost_Per_Unit * o.Quantity),2) BETWEEN 5 AND 10 
		THEN 'Medium Margin'
        ELSE 'High Margin'
    END AS margin_band,

	    ------------------------ Product & Category Insights ------------------------

    COUNT(DISTINCT o.product_id) AS total_products_sold,
    COUNT(DISTINCT p.Category ) AS total_categories_sold,
    ROUND(SUM(o.Quantity) / COUNT(DISTINCT o.product_id), 2) AS avg_basket_size,

	 ------------------------ Channel Performance ------------------------

    SUM(CASE WHEN o.Channel = 'Phone Delivery' THEN 1 ELSE 0 END) AS phone_delivery_orders,
    SUM(CASE WHEN o.Channel = 'Online' THEN 1 ELSE 0 END) AS online_orders,
    SUM(CASE WHEN o.Channel = 'InStore' THEN 1 ELSE 0 END) AS instore_orders,
	---------------------------------------------------------------------------------------
    round(SUM(CASE WHEN o.Channel = 'Phone Delivery' THEN o.Total_Amount ELSE 0 END),2) AS phone_delivery_revenue,
    round(SUM(CASE WHEN o.Channel = 'Online' THEN o.Total_Amount ELSE 0 END),2) AS online_revenue,
    round(SUM(CASE WHEN o.Channel = 'InStore' THEN o.Total_Amount ELSE 0 END),2) AS instore_revenue,
----------------------------------------------------------------------------------------------------------
    CASE 
        WHEN SUM(CASE WHEN o.Channel = 'Phone Delivery' THEN o.Total_Amount ELSE 0 END)
             >= GREATEST(
                    SUM(CASE WHEN o.Channel = 'Online' THEN o.Total_Amount ELSE 0 END),
                    SUM(CASE WHEN o.Channel = 'InStore' THEN o.Total_Amount ELSE 0 END)
                ) THEN 'Phone Delivery'
        WHEN SUM(CASE WHEN o.Channel = 'Online' THEN o.Total_Amount ELSE 0 END)
             >= GREATEST(
                    SUM(CASE WHEN o.Channel = 'Phone Delivery' THEN o.Total_Amount ELSE 0 END),
                    SUM(CASE WHEN o.Channel = 'InStore' THEN o.Total_Amount ELSE 0 END)
                ) THEN 'Online'
        ELSE 'Instore'
    END AS preferred_channel,
--------------------------------------------------------------------------------------------------------------------
round(AVG(Customer_Satisfaction_Score),2) as avg_review
into Store_360
from Stores_info as c
inner join orders_new as o
on c.StoreID = o.Delivered_storeId
inner join OrderPayments_N as n
on o.order_id = n.order_id
inner join Products_Info as p
on o.product_id = p.product_id
inner join OrdersReview_Rating as r
on o.order_id = r.order_id
group by Storeid,seller_city,seller_state,Region






/*--------------------------------------------------------=============================================================================================================
==========================================================================================================================================================================
														Customer Cohort
===========================================================================================================================================================================
=============================================================================================================================================================================*/


DROP TABLE IF EXISTS Customer_Cohort;
GO

WITH CohortBase AS (
    SELECT 
        o.Customer_id,
        -- First purchase month for each customer
        MIN(DATEFROMPARTS(YEAR(bill_date_timestamp), MONTH(bill_date_timestamp), 1)) 
            OVER (PARTITION BY o.Customer_id) AS CohortMonth,
        -- Month of each order
        DATEFROMPARTS(YEAR(bill_date_timestamp), MONTH(bill_date_timestamp), 1) AS PurchaseMonth
    FROM orders_new AS o
),
CohortIndexCalc AS (
    SELECT 
        Customer_id,
        CohortMonth,
        PurchaseMonth,
        DATEDIFF(MONTH, CohortMonth, PurchaseMonth) AS CohortIndex
    FROM CohortBase
)
SELECT 
    CohortMonth,
    CohortIndex,
    COUNT(DISTINCT Customer_id) AS ActiveCustomers
INTO Customer_Cohort
FROM CohortIndexCalc
GROUP BY CohortMonth, CohortIndex
ORDER BY CohortMonth, CohortIndex;






	/*--------------------------------------------------------=============================================================================================================
==========================================================================================================================================================================
														EDA
===========================================================================================================================================================================
=============================================================================================================================================================================
*/select sum(Total_Amount) from orders_new
select sum(revenue_generated) from Order_360
--------------------------------------------------Different aggregate values-----------------------------------------------------------------------
select 
		count(distinct o.order_id) as Total_orders,
		count(distinct o.Customer_id) as Total_customers,
		count(distinct o.product_id) as Total_Products,
		count(distinct StoreID) as total_stores,
		count(distinct c.customer_state) as total_Customer_State,
		count(distinct s.seller_state) as total_Seller_State,
		round(sum(Total_Amount),2) as Total_revenue,
		round(sum(Total_Amount)*1.0/count(distinct o.order_id),2) as Avg_Order_value,
		round(sum(Quantity)*1.0/count(distinct o.order_id),2) as Avg_Order_size,
		round(sum(Total_Amount)/count(distinct o.Customer_id),2) as Revenue_Per_Customer,
		round(sum(Total_Amount)/count(distinct o.Delivered_storeId),2) as Revenue_Per_Store,
		round((sum(Total_Amount)-sum(Cost_Per_Unit * o.Quantity)) * 100/sum(Total_Amount),2) as 'Profit_Margin_%'
from 
orders_new as o 
inner join Customers as c on o.Customer_id = c.Custid
inner join OrderPayments_N as n on o.order_id=n.order_id
inner join Products_Info as p on o.product_id = p.product_id
inner join OrdersReview_Rating as r on o.order_id = r.order_id
inner join Stores_info as s on o.Delivered_storeId = s.StoreID


---------------------------------------------------------------------------------------------------------------------------------------------------------------------------

select format(bill_date_timestamp,'MMM yyyy') as date ,count(distinct Customer_id) as Cust_count,count(Customer_id) as total
from orders_new
group by format(bill_date_timestamp,'MMM yyyy')
order by parse(format(bill_date_timestamp,'MMM yyyy') as datetime)

--------------------------------------------------Repeating vs one time customer-------------------------------------------------

select 'Repeating_customer' as type, count(customer_id) as cust_count , round((count(customer_id)*100)/cast((select count(customer_id) from Customer_360)as float),2) cust_pct
from Customer_360
where TotalOrders > 1
union all
select 'One_time_customer' as type, count(customer_id) as cust_count,round((count(customer_id)*100)/cast((select count(customer_id) from Customer_360) as float) ,2) cust_pct
from Customer_360
where TotalOrders = 1





-------------------------------SALE BASED ON PREMIUM CUST----------------------------------------
SELECT 
		Customer_Standard, 
		ROUND(SUM(revenue_generated),2) AS REV ,
		ROUND((SUM(revenue_generated)*100)/(SELECT SUM(revenue_generated) FROM Customer_360),2) AS REV_PCT,
		SUM(Total_quantity) AS QTY,
		ROUND(SUM(Total_quantity)/(SELECT SUM(Total_quantity) FROM Customer_360),2) AS QTY_PCT,
		COUNT(customer_id) AS total_customers,
		(count(customer_id)*100)/(select count(customer_id) from Customer_360) as cust_pct
FROM Customer_360
GROUP BY Customer_Standard
ORDER BY REV DESC;



--------------------------------Gender wise sales------------------------------------------
select
		Gender,
		round(sum(revenue_generated),2) as revenue,
		round((sum(revenue_generated)*100)/(select sum(revenue_generated) from Order_360),2) as revpct,
		round(count(order_id),2) as Order_count
from Order_360
group by Gender



----------------------------------------Customer State wise sales----------------------
select top 5
		customer_state,
		round(sum(revenue_generated),2) as revenue,
		sum(revenue_generated)/(select sum(revenue_generated) from Order_360) as revpct,
		round(count(order_id),2) as Order_count
from Order_360
group by customer_state
order by revenue desc




-----------------------------------------------------------------------------Top 10 customers by revenue--------------------------------------
SELECT TOP 10
  Custid,
  round(COUNT(1),2) AS order_count,
  SUM(revenue_generated) AS revenue,
  AVG(revenue_generated) AS avg_order_value
FROM Order_360
GROUP BY Custid
ORDER BY revenue DESC;


select top 10 Custid,sum(revenue_generated) as rev,round((sum(revenue_generated)*100)/(select sum(revenue_generated) from Order_360),2) as rev_pct 
from
Order_360
group by Custid
order by rev desc;





--------------------------------------------------------------------RFM segmentation (recency / frequency / monetary)

WITH rfm AS (
  SELECT
    Custid,
    MAX(bill_date_timestamp) AS last_order_date,
    COUNT(*) AS frequency,
    SUM(revenue_generated) AS monetary
  FROM Order_360
  GROUP BY Custid
),
max_date AS (
  SELECT MAX(bill_date_timestamp) AS project_max_date
  FROM Order_360
)
SELECT
  COUNT(*) AS total_customers,
  ROUND(AVG(frequency), 2) AS avg_freq,
  ROUND(AVG(monetary), 2) AS avg_monetary,
  ROUND(AVG(DATEDIFF(DAY, last_order_date, m.project_max_date)), 2) AS avg_recency_days
FROM rfm
CROSS JOIN max_date AS m;


------------------------------------------------------revenue based on different formats-------------------------------------------------------

select 
		sum(case when order_type ='Discounted_order' then revenue_generated else 0 end) as Discounted_Order_revenue,
		sum(case when order_type='Normal_order' then revenue_generated else 0 end) as Normal_order_revenue,
		sum(case when Preferred_Payment_Type = 'credit_card' then revenue_generated else 0 end) as Credit_card_revenue,
		sum(case when Preferred_Payment_Type = 'upi_cash' then revenue_generated else 0 end) as UPI_cash_revenue,
		sum(case when Preferred_Payment_Type = 'Voucher' then revenue_generated else 0 end) as Voucher_revenue,
		sum(case when Preferred_Payment_Type = 'Debit_card' then revenue_generated else 0 end) as Debit_card_revenue,
		sum(case when day_type='weekend' then revenue_generated else 0 end) as weekend_revenue,
		sum(case when day_type = 'weekday' then revenue_generated else 0 end) as weekday_revenue,
		sum(case when Gender = 'F' then revenue_generated else 0 end) as Female_revenue,
		sum(case when Gender = 'M' then revenue_generated else 0 end) as Male_revenue
		
from Order_360



---------------------------------describe() like stat-----------------------------------

WITH percentiles AS (
    SELECT
        PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY revenue_generated) OVER () AS p25,
        PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY revenue_generated) OVER () AS median,
        PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY revenue_generated) OVER () AS p75
    FROM Order_360
)
SELECT
    COUNT(revenue_generated) AS cnt_trans,
	ROUND(STDEVP(revenue_generated), 2) AS stddev,
    ROUND(AVG(revenue_generated), 2) AS mean,
    MIN(revenue_generated) AS min_val,
    -- pick one representative row from the percentile set
    (SELECT TOP 1 p25 FROM percentiles) AS p25,
    (SELECT TOP 1 median FROM percentiles) AS median,
    (SELECT TOP 1 p75 FROM percentiles) AS p75,
	 MAX(revenue_generated) AS max_val
FROM Order_360;



-------------------------------------------------------------------------------Channel performance-----------------------------------

SELECT
  Channel,
  COUNT(1) AS orders,
  SUM(revenue_generated) AS revenue,
  AVG(revenue_generated) AS aov
FROM Order_360
GROUP BY Channel
ORDER BY revenue DESC;



-----------------------------------------------------------------------------------------Discount impact
select 
		order_type,
		count(Custid) as total_customer,
		round(sum(revenue_generated),2) as Total_revenue,
		round(avg(revenue_generated),2) as avg_revenue
from Order_360
group by order_type
--------------------------------Monthly sales---------------------------------------
select
		FORMAT(bill_date_timestamp, 'MMM-yyyy') as Month_year,
		round(sum(revenue_generated),2) as revenue,
		round(count(order_id),2) as Order_count
from Order_360
group by FORMAT(bill_date_timestamp, 'MMM-yyyy')
order by parse(FORMAT(bill_date_timestamp, 'MMM-yyyy') as datetime)

----------------------------------Yearly-Sales---------------------------------------
select
		Year(bill_date_timestamp) as Years,
		round(sum(revenue_generated),2) as revenue,
		round(count(order_id),2) as Order_count
from Order_360
group by Year(bill_date_timestamp)

--------------------------------------daypart-revenue--------------------------------------

select 
		Day_part,
		round(sum(revenue_generated),2) as revenue,
		round(count(order_id),2) as Order_count
from Order_360
group by Day_part


-----------------------------------------channel-sales--------------------------------------
select
		channel,
		round(sum(revenue_generated),2) as revenue,
		round((sum(revenue_generated)*100)/(select sum(revenue_generated) from Order_360),2) as revenue_pct,
		round(count(order_id),2) as Order_count,
		round((sum(total_quantity)*100)/(select sum(total_quantity) from Order_360),2) as qty_pct
from Order_360
group by channel


------------------------------------------mode wise sales-------------------------------

select
		Preferred_Payment_Type,
		round(sum(revenue_generated),2) as revenue,
		round(count(order_id),2) as Order_count
from Order_360
group by Preferred_Payment_Type


----------------------------------------Day wise Sales-----------------------------------
select 
		dayname,
		round(sum(revenue_generated),2) as sales,
		round(count(order_id),2) as Order_count
from Order_360
group by dayname


-------------------------------------------review wise sales----------------------------



select
		ceiling(avg_review) as review,
		round(sum(revenue_generated),2) as revenue,
		count(order_id) as order_count
from Order_360
group by ceiling(avg_review)
order by review asc

-----------------------Cumulative Sum-------------------------------------------------------
SELECT 
    FORMAT(bill_date_timestamp, 'MMM-yyyy') AS Month_Year,
    round(SUM(revenue_generated),2) AS Monthly_Revenue,
    SUM(round(SUM(revenue_generated),2)) OVER (ORDER BY YEAR(bill_date_timestamp), MONTH(bill_date_timestamp)) AS Cumulative_Revenue
FROM Order_360
GROUP BY 
    YEAR(bill_date_timestamp),
    MONTH(bill_date_timestamp),
    FORMAT(bill_date_timestamp, 'MMM-yyyy')
ORDER BY 
    YEAR(bill_date_timestamp),
    MONTH(bill_date_timestamp);




	----------------------------------------------------------------------Product Analysis----------------------------------------------------------------------
---------------------------------Top 10 best-selling products--------------------------------------------------------
SELECT TOP 3 
    p.product_id,
    SUM(o.Quantity) AS Total_Units_Sold,
    round(SUM(o.Total_Amount),2) AS Total_Revenue,
    ROUND(SUM(o.Total_Amount) / SUM(o.Quantity), 2) AS Avg_Selling_Price
FROM orders_new AS o
JOIN Products_Info AS p ON o.product_id = p.product_id
GROUP BY p.product_id
ORDER BY Total_Units_Sold DESC;

-------------------------------Category-wise revenue & profitability

SELECT top 10
    p.Category,
    ROUND(sum(Total_Amount),2) as rev,
	round(SUM(Total_Amount)*100/(SELECT SUM(Total_Amount) FROM orders_new),2) AS REV_PCT
FROM orders_new AS o
JOIN Products_Info AS p ON o.product_id = p.product_id
GROUP BY p.Category
ORDER BY rev DESC;

SELECT top 5
    p.Category,
    ROUND(sum(Total_Amount),2) as rev,
	round(SUM(Total_Amount)*100/(SELECT SUM(Total_Amount) FROM orders_new),2) AS REV_PCT
FROM orders_new AS o
JOIN Products_Info AS p ON o.product_id = p.product_id
GROUP BY p.Category
ORDER BY rev asc;



----------------------------------Average discount by category
SELECT 
    p.Category,
    ROUND(AVG(o.Discount), 2) AS Avg_Discount_Percent
FROM orders_new AS o
JOIN Products_Info AS p ON o.product_id = p.product_id
GROUP BY p.Category
ORDER BY Avg_Discount_Percent DESC;


----------------===================== --------------Store & Channel Performance------------------------------------------------------\

------------------------Revenue by store

SELECT top 5
    s.StoreID,
    round(SUM(o.Total_Amount),2) AS Total_Revenue,
	round(SUM(Total_Amount)*100/(SELECT SUM(Total_Amount) FROM orders_new),2) AS REV_PCT,
    COUNT(DISTINCT o.order_id) AS Total_Orders,
    ROUND(SUM(o.Total_Amount) * 1.0 / COUNT(DISTINCT o.order_id), 2) AS Avg_Order_Value
FROM orders_new AS o
JOIN Stores_info AS s ON o.Delivered_storeId = s.StoreID
GROUP BY s.StoreID
ORDER BY Total_Revenue DESC;

-------------------------Revenue by store state

SELECT 
    s.seller_state,
    round(SUM(o.Total_Amount),2) AS Total_Revenue,
    COUNT(DISTINCT o.order_id) AS Total_Orders,
    ROUND(SUM(o.Total_Amount) * 1.0 / COUNT(DISTINCT o.order_id), 2) AS Avg_Order_Value
FROM orders_new AS o
JOIN Stores_info AS s ON o.Delivered_storeId = s.StoreID
GROUP BY s.seller_state
ORDER BY Total_Revenue DESC;




-----------------------------------------------------------------------------Top 10 stores by revenue----------------------------


SELECT TOP 10
  Delivered_storeId,
  COUNT(1) AS order_count,
  round(SUM(Total_Amount),2) AS revenue,
  round(AVG(Total_Amount),2) AS avg_order_value,
  round((sum(Total_Amount)*100)/(select sum(Total_Amount) from orders_new),2) as Pct_sales
FROM orders_new
GROUP BY Delivered_storeId
ORDER BY revenue DESC;








select Customer_id,count(distinct order_id) order_count
from orders_new
group by Customer_id
order by order_count desc


select * 
from Customer_360
where customer_id = '1149825632'



WITH rfm AS (
SELECT
    Customer_id,
    DATEDIFF(day, MAX(bill_date_timestamp), (SELECT MAX(bill_date_timestamp) FROM orders_new)) AS Recency,
    COUNT(DISTINCT order_id) AS Frequency,
    SUM(Total_Amount) AS Monetary
FROM orders_new
GROUP BY Customer_id
)
SELECT 
MIN(Recency) AS MinRecency,
MAX(Recency) AS MaxRecency,
AVG(Recency) AS AvgRecency
FROM rfm;


;WITH rfm_base AS
(
    SELECT
        Customer_id,
        
        -- Recency
        DATEDIFF(
            DAY,
            MAX(bill_date_timestamp),
            (SELECT MAX(bill_date_timestamp) FROM orders_new)
        ) AS Recency,

        -- Frequency
        COUNT(DISTINCT order_id) AS Frequency,

        -- Monetary
        SUM(Total_Amount) AS Monetary
    FROM orders_new
    GROUP BY Customer_id
), stats as 
(
    SELECT
        MIN(Recency) AS Min_Recency,
        MAX(Recency) AS Max_Recency,
        AVG(Recency) AS Avg_Recency,
        STDEV(Recency) AS Std_Recency,

        MIN(Frequency) AS Min_Frequency,
        MAX(Frequency) AS Max_Frequency,
        AVG(Frequency) AS Avg_Frequency,
        STDEV(Frequency) AS Std_Frequency,

        MIN(Monetary) AS Min_Monetary,
        MAX(Monetary) AS Max_Monetary,
        AVG(Monetary) AS Avg_Monetary,
        STDEV(Monetary) AS Std_Monetary
    FROM rfm_base
)
SELECT *
FROM stats;



-----------------------------------------RFM SCORE--------------------------------------------
select * ,
	CASE 
    WHEN Recency <= 30 THEN 5
    WHEN Recency <= 180 THEN 4
    WHEN Recency <= 365 THEN 3
    WHEN Recency <= 730 THEN 2
    ELSE 1
END AS Recency_Score,
	CASE
    WHEN Frequency >= 6 THEN 5
    WHEN Frequency >= 4 THEN 4
    WHEN Frequency = 3 THEN 3
    WHEN Frequency = 2 THEN 2
    ELSE 1
END AS Frequency_Score,
	CASE
    WHEN revenue_generated >= 3000 THEN 5
    WHEN revenue_generated >= 1000 THEN 4
    WHEN revenue_generated >= 500 THEN 3
    WHEN revenue_generated >= 100 THEN 2
    ELSE 1
END AS monetary_score
from Customer_360


-------------------------------------Cohort Analysis------------------------------

;WITH FirstPurchase AS (
    SELECT
        Customer_id,
        MIN(DATEFROMPARTS(YEAR(bill_date_timestamp), MONTH(bill_date_timestamp), 1)) AS first_month
    FROM orders_new
    GROUP BY Customer_id
),
CustomerMonths AS (
    SELECT
        o.Customer_id,
        DATEFROMPARTS(YEAR(o.bill_date_timestamp), MONTH(o.bill_date_timestamp), 1) AS purchase_month
    FROM orders_new o
),
CohortData AS (
    SELECT
        f.Customer_id,
        f.first_month,
        c.purchase_month,
        DATEDIFF(MONTH, f.first_month, c.purchase_month) AS month_number
    FROM FirstPurchase f
    JOIN CustomerMonths c ON f.Customer_id = c.Customer_id
)
    SELECT
        first_month AS CohortMonth,
        month_number AS MonthOffset,
        COUNT(DISTINCT Customer_id) AS Customers
    FROM CohortData
    GROUP BY first_month, month_number






-----------------------------------------------------------------------------------------------------
-----------------------------------full Cohort analysis---------------------------------------------------
------------------------------------------------------------------------------------------------------




;WITH FirstPurchase AS (
    SELECT
        Customer_id,
        MIN(DATEFROMPARTS(YEAR(bill_date_timestamp), MONTH(bill_date_timestamp), 1)) AS first_month
    FROM orders_new
    GROUP BY Customer_id
),
CustomerMonths AS (
    SELECT
        o.Customer_id,
        DATEFROMPARTS(YEAR(o.bill_date_timestamp), MONTH(o.bill_date_timestamp), 1) AS purchase_month
    FROM orders_new o
),
CohortData AS (
    SELECT
        f.Customer_id,
        f.first_month,
        c.purchase_month,
        DATEDIFF(MONTH, f.first_month, c.purchase_month) AS month_number
    FROM FirstPurchase f
    JOIN CustomerMonths c ON f.Customer_id = c.Customer_id
),
CohortData1 AS (
    SELECT
        first_month AS CohortMonth,
        month_number AS MonthOffset,
        COUNT(DISTINCT Customer_id) AS Customers
    FROM CohortData
    GROUP BY first_month, month_number
)

-- ✅ Cohort Pivot (Month0 to Month12)
SELECT 
    FORMAT(CohortMonth,'MMM-yyyy') AS CohortMonth,
    ISNULL([0],0) AS Month0,
    ISNULL([1],0) AS Month1,
    ISNULL([2],0) AS Month2,
    ISNULL([3],0) AS Month3,
    ISNULL([4],0) AS Month4,
    ISNULL([5],0) AS Month5,
    ISNULL([6],0) AS Month6,
    ISNULL([7],0) AS Month7,
    ISNULL([8],0) AS Month8,
    ISNULL([9],0) AS Month9,
    ISNULL([10],0) AS Month10,
    ISNULL([11],0) AS Month11,
    ISNULL([12],0) AS Month12
FROM (
    SELECT 
        CohortMonth, 
        MonthOffset, 
        Customers
    FROM CohortData1
) AS src
PIVOT (
    SUM(Customers)
    FOR MonthOffset IN ([0],[1],[2],[3],[4],[5],[6],[7],[8],[9],[10],[11],[12])
) AS p
ORDER BY PARSE(FORMAT(CohortMonth,'MMM-yyyy') AS datetime);;








select * from Customer_360

select * from Order_360

select * from Store_360