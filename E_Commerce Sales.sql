drop table if exists products;

create table products(
product_id serial primary key,
product_name varchar(50) not null,
category varchar(50) not null,
price numeric(10,2)
)

drop table if exists customers;

create table customers(
customer_id serial primary key,
customer_name varchar(100) not null,
city varchar(50) not null,
signup_date date 
)


drop table if exists orders;

create table orders(
order_id serial primary key,
customer_id int not null,
order_date date,
status varchar(50)
)


drop table if exists order_items;

create table order_items(
order_item_id serial primary key,
order_id int not null,
product_id int not null,
quantity int not null,
unit_price numeric(10,2),
line_total numeric(10,2)
)


drop table if exists payments;

create table payments(
payment_id serial primary key,
order_id int not null,
customer_id int not null,
payment_date date not null,
amount numeric(10,2),
payment_method varchar(50),
payment_status varchar(50)
)


select * from products;
select * from customers;
select * from orders;
select * from order_items;
select * from payments;


--1) Top 10 customers by lifetime value
--Find highest revenue customers.

select c.customer_id, c.customer_name, 
count(p.payment_id) as total_payment,
Sum(p.amount) as total_amount
from customers c
join payments p
on p.customer_id=c.customer_id
where payment_status='Paid'
group by c.customer_id, c.customer_name
order by total_amount desc
limit 10;


--2) Monthly sales trend with cumulative revenue
--Track growth month over month.
WITH monthly_revenue as 
(Select date_trunc('month', payment_date) as monthly,
sum(amount) as total_revenue
from payments
where payment_status='Paid'
group by monthly)
select monthly, total_revenue, 
Sum(total_revenue) over(order by monthly)
as cumulative_revenue 
from monthly_revenue
order by monthly;


--3) Category-wise revenue contribution %
--Percentage share of each category.

WITH total_revenue as (Select p.category, sum(oi.line_total) as total_amount
from products p
join order_items oi
on p.product_id=oi.product_id
join payments pm
on oi.order_id=pm.order_id
join orders o on
pm.order_id=o.order_id
where o.status='Delivered'
group by p.category)
select category, total_amount,
round(total_amount*100/sum(total_amount) over(),2) as category_percentage
from total_revenue
group by category, total_amount
order by category_percentage desc;


--4) Most returned product categories
--Analyze return-heavy categories.

Select p.category, count(o.order_id) as orders_returned,
sum(oi.line_total) as revenue_loss
from products p
join order_items oi
on p.product_id=oi.product_id
join orders o
on o.order_id=oi.order_id
where o.status='Returned'
group by p.category
order by orders_returned desc;


--5) Average order value by city
--Customer spending behavior by location.

select c.city,
count(p.order_id) avg_orders,
round(avg(p.amount),2) as avg_amount
from customers c
join payments p
on c.customer_id=p.customer_id
where payment_status='Paid'
group by c.city
order by avg_amount desc;


--6) Customer repeat purchase rate (within 30 days)
--Retention and loyalty KPI.

WITH ordered_purchases AS (
SELECT
customer_id,
order_date,
LEAD(order_date) OVER (
PARTITION BY customer_id
ORDER BY order_date
) AS next_order_date
FROM orders
WHERE status = 'Delivered'
),
repeat_within_30 AS (
    SELECT
        customer_id
    FROM ordered_purchases
    WHERE next_order_date IS NOT NULL
      AND next_order_date <= order_date + INTERVAL '30 days'
    GROUP BY customer_id
),
total_buyers AS (
    SELECT COUNT(DISTINCT customer_id) AS total_customers
    FROM orders
    WHERE status = 'Delivered'
)
SELECT
    (SELECT COUNT(*) FROM repeat_within_30) AS repeat_customers,
    (SELECT total_customers FROM total_buyers) AS total_customers,
    ROUND(
        (SELECT COUNT(*) FROM repeat_within_30) * 100.0 /
        (SELECT total_customers FROM total_buyers),
        2
    ) AS repeat_purchase_rate_percentage;


--7) Top 3 products by revenue in each category
--Use DENSE_RANK().

WITH product_revenue AS (
    SELECT
        p.category,
        p.product_id,
        p.product_name,
        ROUND(SUM(oi.line_total), 2) AS product_revenue
    FROM products p
    JOIN order_items oi
        ON p.product_id = oi.product_id
    JOIN orders o
        ON oi.order_id = o.order_id
    WHERE o.status = 'Delivered'
    GROUP BY
        p.category,
        p.product_id,
        p.product_name
),
ranked_products AS (
    SELECT
        *,
        DENSE_RANK() OVER (
            PARTITION BY category
            ORDER BY product_revenue DESC
        ) AS rank_num
    FROM product_revenue
)
SELECT
    category,
    product_id,
    product_name,
    product_revenue
FROM ranked_products
WHERE rank_num <= 3
ORDER BY category, product_revenue DESC;


--8) Payment method contribution
--UPI vs Card vs COD revenue share.

WITH payment_summary AS (
    SELECT
        payment_method,
        COUNT(payment_id) AS total_transactions,
        ROUND(SUM(amount), 2) AS total_revenue
    FROM payments
    WHERE payment_status = 'Paid'
    GROUP BY payment_method
)
SELECT
    payment_method,
    total_transactions,
    total_revenue,
    ROUND(
        total_revenue * 100.0 /
        SUM(total_revenue) OVER (),
        2
    ) AS revenue_contribution_percentage
FROM payment_summary
ORDER BY total_revenue DESC;


--9) Refund rate by city
--Fraud / service issue hotspot analysis.

select c.city, Count(p.Payment_status) as Total_orders,
Count(*) Filter(where p.payment_status='Refunded') as refunded_orders,
count(*) filter (where p.payment_status='Refunded') *100/ Count(p.Payment_status) as Refund_percentage
from customers c
join payments p
ON c.customer_id=p.customer_id
group by c.city
order by Refund_percentage desc;


--10) Customer cohort retention by signup month
--Very strong real-world analytics use case

WITH cohort as (
select Customer_id,
Date_trunc('month', signup_date) as cohort_month
from customers
),
orders_confirmed as (
select customer_id,
Date_trunc('month', order_date) as order_month
from orders
where Status='Delivered'
),

cohort_table as (
select
c.cohort_month,
o.order_month,
c.customer_id,
(Extract(year from order_month) - Extract(year from cohort_month)) *12 +
(Extract(month from order_month) - Extract(month from cohort_month)) as Month_number
From cohort c
join orders_confirmed o
on c.customer_id=o.customer_id
),

cohort_counts as ( 
select
cohort_month, month_number,
count(Distinct customer_id) as active_users
from cohort_table
group by cohort_month, month_number
),

cohort_size as ( select
cohort_month, count(Distinct customer_id) as Total_users
from cohort
group by cohort_month
)

Select
cc.cohort_month,
cc.Month_number,
cc.active_users,
cs.total_users,
Round(cc.active_users*100/ cs.total_users, 2) as Retention_percentage
from cohort_counts cc
Join cohort_size cs
On cc.cohort_month=cs.cohort_month
order by cc.cohort_month, cc.Month_number;

