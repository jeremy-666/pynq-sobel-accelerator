# 產生測試用 bitstream (PS + 控制 IP + 假核心)
# 先跑 package_ip.tcl，再跑：vivado -mode batch -source build_test.tcl
set here [file normalize [file dirname [info script]]]
set root [file normalize $here/..]
set prj  $root/build/ctrl_test

file mkdir $root/build
create_project -force ctrl_test $prj -part xc7z020clg400-1
set_property ip_repo_paths $root/ip_repo [current_project]
update_ip_catalog
add_files -norecurse $root/rtl/dummy_core4.v
update_compile_order -fileset sources_1

create_bd_design sobel_ctrl_test
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7 ps7]
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" Master "Disable" Slave "Disable"} $ps
set_property -dict [list CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100}] $ps

create_bd_cell -type ip -vlnv ncku.edu.tw:user:sobel_axi_ctrl:1.0 ctrl
create_bd_cell -type module -reference dummy_core4 cores
apply_bd_automation -rule xilinx.com:bd_rule:axi4 \
    -config {Master "/ps7/M_AXI_GP0" Clk "Auto"} [get_bd_intf_pins ctrl/s_axi]

connect_bd_net [get_bd_pins ps7/FCLK_CLK0]   [get_bd_pins cores/clk]
connect_bd_net [get_bd_pins ctrl/core_rst_n] [get_bd_pins cores/rst_n]
connect_bd_net [get_bd_pins ctrl/core_start] [get_bd_pins cores/start]
connect_bd_net [get_bd_pins ctrl/core_mode]  [get_bd_pins cores/mode]
connect_bd_net [get_bd_pins cores/done]      [get_bd_pins ctrl/core_done]

assign_bd_address
validate_bd_design
save_bd_design

make_wrapper -files [get_files sobel_ctrl_test.bd] -top -import
set_property top sobel_ctrl_test_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "implementation failed" }

file copy -force $prj/ctrl_test.runs/impl_1/sobel_ctrl_test_wrapper.bit $root/python/sobel_ctrl_test.bit
# .hwh 的位置隨 Vivado 版本不同
set hwh [concat \
    [glob -nocomplain $prj/ctrl_test.gen/sources_1/bd/sobel_ctrl_test/hw_handoff/*.hwh] \
    [glob -nocomplain $prj/ctrl_test.srcs/sources_1/bd/sobel_ctrl_test/hw_handoff/*.hwh]]
if {[llength $hwh] == 0} { error "hwh not found" }
file copy -force [lindex $hwh 0] $root/python/sobel_ctrl_test.hwh
puts "DONE: python/sobel_ctrl_test.bit + .hwh"
