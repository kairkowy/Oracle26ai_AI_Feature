WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
SET SERVEROUTPUT ON
@@deep_nl2sql_00_precheck.sql
@@deep_nl2sql_01_graph.sql
@@deep_nl2sql_02_graph_tool.sql
@@deep_nl2sql_03_agents.sql