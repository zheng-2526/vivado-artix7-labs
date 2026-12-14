# Vivado 2019.2   vivado -mode batch -source build.tcl
# Optional output directory and default N: -tclargs build64 64
set root [file dirname [file normalize [info script]]]
set target [file join $root build]
if {[llength $argv] > 0} { set target [file normalize [lindex $argv 0]] }
file mkdir $target
set part xc7a200tfbg676-2
set top multi_cycle_cpu_display
set lcd [file join $root lcd_module.dcp]
if {![file exists $lcd]} {set lcd [file join $root .. common lcd_module.dcp]}
set pins [file join $root board.xdc]
set_param general.maxThreads 2

# Preserve the source encoding (GBK or UTF-8). The .coe is authoritative in this build.
proc raw_read {path} {
    set h [open $path rb]
    set s [read $h]
    close $h
    return $s
}
set coe [raw_read [file join $root inst_multicycle.coe]]
if {![regexp -nocase {memory_initialization_radix\s*=\s*16\s*;\s*memory_initialization_vector\s*=\s*([^;]+);} $coe -> vec]} {
    error "Expected a hexadecimal COE with a terminated vector"
}
set words [regexp -all -inline {[^,\s]+} $vec]
if {[llength $words] != 21} { error "Expected exactly 21 instructions" }
foreach word $words {
    if {![regexp {^[0-9A-Fa-f]{8}$} $word]} {error "Bad instruction: $word"}
}
if {[llength $argv] > 1} {
    set n [lindex $argv 1]
    if {![regexp {^[0-9]{1,5}$} $n]} {error "N must be decimal"}
    scan $n %d n
    if {$n > 32767} {error "Expected 0 to 32767"}
    lset words 0 [format "2409%04X" $n]
}
if {![regexp {^2409[0-7]} [lindex $words 0]]} {error "First word must be 24090000 to 24097FFF"}
set src [raw_read [file join $root multi_cycle_sqrt.v]]
for {set i 0} {$i < 21} {incr i} {
    set pat [format {words\[\s*%d\]\s*=\s*32'h[0-9a-fA-F]{8};} $i]
    set new [format {words[%2d] = 32'h%s;} $i [lindex $words $i]]
    if {[regsub -all $pat $src $new src] != 1} {error "ROM slot $i missing or duplicated"}
}
set rtl [file join $target rom_bound.v]
set f [open $rtl wb]
puts -nonewline $f $src
close $f
set cp [file join $target synthesized.dcp]
set bit [file join $target 14multi_cycle_sqrt_SW_STEP1.bit]
puts "SQRT ROM: $words"

create_project -in_memory -part $part
set_param synth.vivado.isSynthRun true
add_files -quiet $lcd
set_property used_in_implementation false [get_files $lcd]
read_verilog $rtl
read_xdc $pins
set_property used_in_implementation false [get_files $pins]
synth_design -top $top -part $part -flatten_hierarchy rebuilt
write_checkpoint -force -noxdef $cp
close_project

create_project -in_memory -part $part
set_param synth.vivado.isSynthRun false
set_property design_mode GateLvl [current_fileset]
add_files -quiet [list $cp $lcd]
read_xdc $pins
link_design -top $top -part $part
set q [get_pins -quiet u_lcd/clk_2_reg/Q]
set c [get_pins -quiet u_lcd/clk_2_reg/C]
if {[llength $q] == 1 && [llength $c] == 1} {
    create_generated_clock -name lcd_draw_clk -source $c -divide_by 2 $q
}
opt_design
place_design
phys_opt_design
route_design
report_drc -file [file join $target drc.rpt]
report_utilization -file [file join $target utilization.rpt]
report_io -file [file join $target io.rpt]
report_timing_summary -file [file join $target timing.rpt]
foreach kind {min max} {
    set path [get_timing_paths -delay_type $kind -max_paths 1]
    if {![llength $path] || [get_property SLACK $path]<0} {error "Timing failed: $kind"}
}
write_bitstream -force $bit
close_project
puts "SQRT PASS [lindex $words 0] $bit"
