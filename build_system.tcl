# 完整系統：PS + AXI DMA + sobel_axi_ctrl + sobel_axis_bridge（四核 V4）
# 放在repo最外層，執行：vivado -mode batch -source build_system.tcl
set root [file normalize [file dirname [info script]]]
set prj  $root/build/sobel_system
set out  $root/build/output

set board [lindex [get_board_parts -quiet *pynq-z2*] end]
if {$board eq ""} { error "找不到 PYNQ-Z2 board files，請先安裝" }

create_project -force sobel_system $prj -part xc7z020clg400-1
set_property board_part $board [current_project]

foreach f {
    conv_speed_up_pipeline_in_read_pixel_v4.v
    sobel_core_wrapper.v
    bram_dual_port.v
    sobel_quad_top_mem.v
    sobel_axis_bridge.v
    sobel_ctrl/rtl/sobel_axi_ctrl.v
} {
    add_files -norecurse $root/$f
}
update_compile_order -fileset sources_1

create_bd_design sobel

#IP
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7 ps7]
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "1" Master "Disable" Slave "Disable"} $ps
set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_USE_S_AXI_HP0 {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100}] $ps

set dma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma axi_dma_0]
set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_sg_length_width {23} \
    CONFIG.c_include_mm2s {1} \
    CONFIG.c_include_s2mm {1}] $dma

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset rst
set sc_ctrl [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect sc_ctrl]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] $sc_ctrl
set sc_mem [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect sc_mem]
set_property -dict [list CONFIG.NUM_SI {2} CONFIG.NUM_MI {1}] $sc_mem

create_bd_cell -type module -reference sobel_axi_ctrl    ctrl
create_bd_cell -type module -reference sobel_axis_bridge bridge

#時脈
connect_bd_net [get_bd_pins ps7/FCLK_CLK0] \
    [get_bd_pins ps7/M_AXI_GP0_ACLK] [get_bd_pins ps7/S_AXI_HP0_ACLK] \
    [get_bd_pins rst/slowest_sync_clk] \
    [get_bd_pins sc_ctrl/aclk] [get_bd_pins sc_mem/aclk] \
    [get_bd_pins axi_dma_0/s_axi_lite_aclk] \
    [get_bd_pins axi_dma_0/m_axi_mm2s_aclk] \
    [get_bd_pins axi_dma_0/m_axi_s2mm_aclk] \
    [get_bd_pins ctrl/s_axi_aclk] [get_bd_pins bridge/clk]

#重置
connect_bd_net [get_bd_pins ps7/FCLK_RESET0_N] [get_bd_pins rst/ext_reset_in]
connect_bd_net [get_bd_pins rst/peripheral_aresetn] \
    [get_bd_pins sc_ctrl/aresetn] [get_bd_pins sc_mem/aresetn] \
    [get_bd_pins axi_dma_0/axi_resetn] [get_bd_pins ctrl/s_axi_aresetn]

#AXI
connect_bd_intf_net [get_bd_intf_pins ps7/M_AXI_GP0]  [get_bd_intf_pins sc_ctrl/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins sc_ctrl/M00_AXI] [get_bd_intf_pins axi_dma_0/S_AXI_LITE]
connect_bd_intf_net [get_bd_intf_pins sc_ctrl/M01_AXI] [get_bd_intf_pins ctrl/s_axi]
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_MM2S] [get_bd_intf_pins sc_mem/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_S2MM] [get_bd_intf_pins sc_mem/S01_AXI]
connect_bd_intf_net [get_bd_intf_pins sc_mem/M00_AXI] [get_bd_intf_pins ps7/S_AXI_HP0]

#AXI-Stream
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXIS_MM2S] [get_bd_intf_pins bridge/s_axis]
connect_bd_intf_net [get_bd_intf_pins bridge/m_axis] [get_bd_intf_pins axi_dma_0/S_AXIS_S2MM]

#控制訊號
connect_bd_net [get_bd_pins ctrl/core_rst_n] [get_bd_pins bridge/rst_n]
connect_bd_net [get_bd_pins ctrl/core_start] [get_bd_pins bridge/core_start]
connect_bd_net [get_bd_pins ctrl/core_mode]  [get_bd_pins bridge/core_mode]
connect_bd_net [get_bd_pins bridge/core_done] [get_bd_pins ctrl/core_done]

assign_bd_address
validate_bd_design
save_bd_design

make_wrapper -files [get_files sobel.bd] -top -import
set_property top sobel_wrapper [current_fileset]
update_compile_order -fileset sources_1

#合成、佈線、bitstream
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "建置失敗，請查看 $prj/sobel_system.runs 裡的 log"
}

#報告與匯出
file mkdir $out
open_run impl_1
report_utilization -hierarchical -file $out/utilization.rpt
report_timing_summary -max_paths 10 -file $out/timing.rpt
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
if {$wns < 0 || $whs < 0} { error "時序未通過：WNS=$wns WHS=$whs，不匯出 bitstream" }

file copy -force $prj/sobel_system.runs/impl_1/sobel_wrapper.bit $out/sobel.bit
set hwh [concat \
    [glob -nocomplain $prj/sobel_system.gen/sources_1/bd/sobel/hw_handoff/sobel.hwh] \
    [glob -nocomplain $prj/sobel_system.srcs/sources_1/bd/sobel/hw_handoff/sobel.hwh]]
if {[llength $hwh] == 0} { error "找不到 .hwh" }
file copy -force [lindex $hwh 0] $out/sobel.hwh
puts "DONE: $out/sobel.bit + sobel.hwh, WNS=$wns ns"
