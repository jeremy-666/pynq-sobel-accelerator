#在Vivado Tcl Console執行（Implementation完成後)：source report.tcl
open_run impl_1
file mkdir reports
report_utilization -hierarchical -file reports/utilization.rpt
report_timing_summary -max_paths 10 -file reports/timing.rpt
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set T   [get_property PERIOD [lindex [get_clocks] 0]]
puts "Period = $T ns, WNS = $wns ns, 估計 Fmax = [expr {1000.0 / ($T - $wns)}] MHz"
