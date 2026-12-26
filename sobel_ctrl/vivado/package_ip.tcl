# 封裝 IP：vivado -mode batch -source package_ip.tcl
# 結果在 ../ip_repo/sobel_axi_ctrl
set here [file normalize [file dirname [info script]]]
set root [file normalize $here/..]
set out  $root/ip_repo/sobel_axi_ctrl

file mkdir $root/build
create_project -force pack_tmp $root/build/pack_tmp -part xc7z020clg400-1
add_files -norecurse $root/rtl/sobel_axi_ctrl.v
set_property top sobel_axi_ctrl [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $out -vendor ncku.edu.tw -library user \
    -taxonomy /UserIP -import_files -force
set core [ipx::current_core]
set_property name         sobel_axi_ctrl $core
set_property version      1.0 $core
set_property display_name "Sobel AXI-Lite Control" $core
set_property description  "start/done/reset/cycle counter for the Sobel cores" $core
set_property supported_families {zynq Production} $core
ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity $core
ipx::save_core $core
close_project
puts "DONE: $out"
