if {[info exists ::env(HOME)] && [file exists "$::env(HOME)/.questa_font.tcl"]} { source "$::env(HOME)/.questa_font.tcl" }
view wave
add wave -divider "UART 2-FF Sync"
add wave -radix binary /tb_apb_uart_spi/clk
add wave -radix binary /tb_apb_uart_spi/dut/tick16
add wave -radix binary /tb_apb_uart_spi/uart_txd
add wave -radix binary /tb_apb_uart_spi/dut/u_rx/rx_meta
add wave -radix binary /tb_apb_uart_spi/dut/u_rx/rx_s

configure wave -namecolwidth 340
configure wave -valuecolwidth 150
configure wave -justifyvalue left
configure wave -signalnamewidth 1
configure wave -rowmargin 16
configure wave -childrowmargin 6
configure wave -timelineunits ns
wave zoom range 550ns 770ns
