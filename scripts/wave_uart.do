if {[info exists ::env(HOME)] && [file exists "$::env(HOME)/.questa_font.tcl"]} { source "$::env(HOME)/.questa_font.tcl" }
view wave
add wave -divider "UART Frame 0x55"
add wave -radix binary   /tb_apb_uart_spi/uart_txd
add wave -radix unsigned /tb_apb_uart_spi/dut/u_rx/state
add wave -radix unsigned /tb_apb_uart_spi/dut/u_rx/bit_idx
add wave -radix binary   /tb_apb_uart_spi/dut/u_rx/valid
add wave -color red -radix binary /tb_apb_uart_spi/dut/u_rx/frame_err
add wave -radix hex      /tb_apb_uart_spi/dut/u_rx/data

configure wave -namecolwidth 340
configure wave -valuecolwidth 150
configure wave -justifyvalue left
configure wave -signalnamewidth 1
configure wave -rowmargin 16
configure wave -childrowmargin 6
configure wave -timelineunits ns
wave zoom range 0ns 92000ns
