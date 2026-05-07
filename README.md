# SAP Financial Snapshot Engine: YTD Trial Balance

## 📌 Overview
This project implements a high-performance **Financial Trial Balance (Balancete)** engine within **Snowflake**, utilizing **Dynamic Tables**. 

The solution transforms raw data from the SAP S/4HANA **Universal Journal (ACDOCA)** into a persistent, cumulative matrix. This architecture ensures that every Account, Company, and Business Area has a reported balance for every month of the fiscal year, even in periods with no new transactions (Snapshotting).

## 🛠 Key Features
* **Year-To-Date (YTD) Logic:** Uses SQL Window Functions to calculate cumulative balances per fiscal year.
* **Date Dimension Matrix:** Dynamically generates years and months to prevent "data gaps" in financial reporting.
* **SAP Master Data Integration:** Joins GL Accounts (`SKA1`, `SKB1`) and Company Codes (`T001`) to provide a fully described financial statement.
* **Dynamic Tables:** Automated data refresh and simplified ETL maintenance within the Snowflake environment.

## 💼 Business Impact
* **Reliability:** Guarantees that the Trial Balance is always complete and synchronized with the ERP.
* **Auditability:** Provides a clear history of account evolution month-over-month.
* **Performance:** Offloads heavy YTD calculations from the BI layer (Qlik/PowerBI) to the Data Warehouse, resulting in faster dashboard loading times.

## ⚙️ How to Use
The script creates a persistent table that serves as the "Financial Truth" for Profit & Loss (P&L) and Balance Sheet reports. It handles currency/amounts (`HSL`), business divisions (`RBUSA`), and fiscal periods (`FISCYEARPER`) according to standard SAP logic.
