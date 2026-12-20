/* Day 119: Extreme SQL Mastery. Compile with g++ -std=c++17 -O2. */
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
struct Order{int id,customer;string date,region,product;int qty;double price,cost;};
const string SQL="WITH RECURSIVE calendar(day) AS (SELECT MIN(order_date) FROM orders UNION ALL SELECT day+1 FROM calendar WHERE day < (SELECT MAX(order_date) FROM orders)), daily AS (SELECT order_date,SUM(quantity*unit_price) AS revenue FROM orders GROUP BY order_date), filled AS (SELECT c.day,COALESCE(d.revenue,0) AS revenue FROM calendar c LEFT JOIN daily d ON d.order_date=c.day), analytics AS (SELECT day,revenue,AVG(revenue) OVER(ORDER BY day ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rolling_three_days,LAG(revenue) OVER(ORDER BY day) AS previous_day,SUM(revenue) OVER(ORDER BY day ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_revenue FROM filled) SELECT day,revenue,ROUND(rolling_three_days,2) AS rolling_three_days,previous_day,ROUND(running_revenue,2) AS running_revenue,ROUND(100.0*(revenue-previous_day)/NULLIF(previous_day,0),2) AS change_pct FROM analytics ORDER BY day;";
vector<Order> orders={
{1,101,"2026-01-01","North","Laptop",1,1200,800},{2,102,"2026-01-01","South","Mouse",2,25,10},{3,103,"2026-01-02","East","Keyboard",1,75,40},{4,101,"2026-01-03","North","Monitor",1,300,180},{5,104,"2026-01-04","West","Laptop",1,1100,760},{6,102,"2026-01-05","South","Keyboard",2,70,35},{7,105,"2026-01-06","East","Mouse",3,24,9},{8,103,"2026-01-07","East","Monitor",1,320,190},{9,106,"2026-01-08","West","Laptop",1,1150,790},{10,101,"2026-01-09","North","Mouse",4,22,8},{11,104,"2026-01-10","West","Monitor",1,310,185},{12,105,"2026-01-12","East","Laptop",1,1250,820},{13,106,"2026-01-13","West","Keyboard",1,80,42},{14,102,"2026-01-15","South","Monitor",1,290,175}
};
int main(){try{set<int>ids;for(const auto&o:orders)if(o.id<=0||!ids.insert(o.id).second||o.qty<=0||o.price<0||o.cost<0)throw runtime_error("Invalid record");cout<<"Day 119: Extreme SQL Mastery\\n"<<SQL<<"\\n";map<string,double> daily;for(const auto&o:orders)daily[o.date]+=o.qty*o.price;double running=0;int n=0;vector<double> recent;for(const auto&[day,value]:daily){running+=value;recent.push_back(value);if(recent.size()>3)recent.erase(recent.begin());double avg=0;for(double x:recent)avg+=x;avg/=recent.size();cout<<day<<" | revenue="<<value<<" | moving_avg="<<avg<<" | running="<<running<<"\\n";++n;}return 0;}catch(const exception&e){cerr<<e.what()<<"\\n";return 1;}}
