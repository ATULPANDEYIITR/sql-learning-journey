"use strict";
/**
 * Day 110: SQL for Data Science. Node.js standard-library demonstration.
 * Run: node day_110_SQL_for_data_science.js
 */
const DAY=110, TOPIC="SQL for Data Science", MODE="features";
const SQL="WITH features AS (SELECT customer_id, COUNT(*) AS frequency, SUM(quantity * unit_price) AS monetary_value, AVG(quantity * unit_price) AS average_order_value, SUM(quantity * (unit_price - unit_cost)) AS gross_profit, DATE '2026-01-31' - MAX(order_date) AS recency_days FROM orders GROUP BY customer_id) SELECT customer_id, frequency, ROUND(monetary_value,2) AS monetary_value, ROUND(average_order_value,2) AS average_order_value, ROUND(gross_profit,2) AS gross_profit, recency_days, CASE WHEN frequency >= 3 THEN 1 ELSE 0 END AS frequent_customer FROM features ORDER BY customer_id;";
const orders=[
  {id:1,customerId:101,date:"2026-01-01",region:"North",channel:"Online",product:"Laptop",quantity:1,unitPrice:1200,unitCost:800},
  {id:2,customerId:102,date:"2026-01-01",region:"South",channel:"Store",product:"Mouse",quantity:2,unitPrice:25,unitCost:10},
  {id:3,customerId:103,date:"2026-01-02",region:"East",channel:"Online",product:"Keyboard",quantity:1,unitPrice:75,unitCost:40},
  {id:4,customerId:101,date:"2026-01-03",region:"North",channel:"Online",product:"Monitor",quantity:1,unitPrice:300,unitCost:180},
  {id:5,customerId:104,date:"2026-01-04",region:"West",channel:"Partner",product:"Laptop",quantity:1,unitPrice:1100,unitCost:760},
  {id:6,customerId:102,date:"2026-01-05",region:"South",channel:"Store",product:"Keyboard",quantity:2,unitPrice:70,unitCost:35},
  {id:7,customerId:105,date:"2026-01-06",region:"East",channel:"Online",product:"Mouse",quantity:3,unitPrice:24,unitCost:9},
  {id:8,customerId:103,date:"2026-01-07",region:"East",channel:"Online",product:"Monitor",quantity:1,unitPrice:320,unitCost:190},
  {id:9,customerId:106,date:"2026-01-08",region:"West",channel:"Partner",product:"Laptop",quantity:1,unitPrice:1150,unitCost:790},
  {id:10,customerId:101,date:"2026-01-09",region:"North",channel:"Online",product:"Mouse",quantity:4,unitPrice:22,unitCost:8},
  {id:11,customerId:104,date:"2026-01-10",region:"West",channel:"Partner",product:"Monitor",quantity:1,unitPrice:310,unitCost:185},
  {id:12,customerId:105,date:"2026-01-12",region:"East",channel:"Online",product:"Laptop",quantity:1,unitPrice:1250,unitCost:820},
  {id:13,customerId:106,date:"2026-01-13",region:"West",channel:"Partner",product:"Keyboard",quantity:1,unitPrice:80,unitCost:42},
  {id:14,customerId:102,date:"2026-01-15",region:"South",channel:"Store",product:"Monitor",quantity:1,unitPrice:290,unitCost:175}
];
const revenue=o=>o.quantity*o.unitPrice;
const profit=o=>o.quantity*(o.unitPrice-o.unitCost);
function validate(rows){
 const ids=new Set();
 for(const r of rows){
  if(!Number.isSafeInteger(r.id)||r.id<=0||ids.has(r.id)) throw new Error("Invalid or duplicate order ID");
  if(!Number.isSafeInteger(r.quantity)||r.quantity<=0) throw new Error("Quantity must be positive");
  if(!Number.isFinite(r.unitPrice)||r.unitPrice<0||!Number.isFinite(r.unitCost)||r.unitCost<0) throw new Error("Invalid financial values");
  if(!/^\d{4}-\d{2}-\d{2}$/.test(r.date)) throw new Error("Invalid date format");
  ids.add(r.id);
 }
}
function group(rows,key){const out=new Map();for(const row of rows){const k=key(row);if(!out.has(k))out.set(k,[]);out.get(k).push(row);}return out;}
function print(title,rows){console.log("\n"+title);for(const row of rows)console.log(row);}
function run(){
 validate(orders);
 console.log("Day "+DAY+" | "+TOPIC);
 console.log("SQL pattern:\n"+SQL);
 if(MODE==="features"){
  const out=[...group(orders,o=>o.customerId)].map(([id,a])=>({customerId:id,frequency:a.length,monetary:a.reduce((n,o)=>n+revenue(o),0),aov:a.reduce((n,o)=>n+revenue(o),0)/a.length,profit:a.reduce((n,o)=>n+profit(o),0)}));
  print("CUSTOMER FEATURE TABLE",out);
 } else if(MODE==="python"){
  const region="North"; const found=orders.filter(o=>o.region===region);
  console.log("Bound value:",region,"matching rows:",found.length);
  print("DB-API RESULT PREVIEW",found.map(o=>({orderId:o.id,date:o.date,revenue:revenue(o)})));
 } else if(MODE==="pandas"){
  const out=[...group(orders,o=>o.region+"|"+o.product)].map(([key,a])=>({region:key.split("|")[0],product:key.split("|")[1],orders:a.length,revenue:a.reduce((n,o)=>n+revenue(o),0)}));
  print("DATAFRAME GROUPBY PREVIEW",out);
  console.log("Pandas workflow: read bounded SQL rows, inspect dtypes, groupby, validate, then write to a reporting table.");
 } else {
  const p={region:"North",limit:5,offset:0};
  if(!Number.isInteger(p.limit)||p.limit<1||p.limit>100||!Number.isInteger(p.offset)||p.offset<0) throw new Error("Invalid pagination");
  const result=orders.filter(o=>o.region===p.region).sort((a,b)=>b.date.localeCompare(a.date)||b.id-a.id).slice(p.offset,p.offset+p.limit);
  print("API PAGINATED RESULT",result.map(o=>({orderId:o.id,date:o.date,region:o.region,revenue:revenue(o)})));
 }
}
try{run();}catch(error){console.error("Execution failed:",error.message);process.exitCode=1;}
