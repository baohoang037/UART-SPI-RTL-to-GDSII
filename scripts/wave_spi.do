if {[info exists ::env(HOME)] && [file exists "$::env(HOME)/.questa_font.tcl"]} { source "$::env(HOME)/.questa_font.tcl" }
view wave
add wave -divider "SPI Mode 0"
add wave -radix binary   /tb_apb_uart_spi/clk
add wave -radix binary   /tb_apb_uart_spi/spi_cs_n
add wave -radix binary   /tb_apb_uart_spi/spi_sclk
add wave -radix binary   /tb_apb_uart_spi/spi_mosi
add wave -radix binary   /tb_apb_uart_spi/spi_miso
add wave -radix unsigned /tb_apb_uart_spi/dut/u_spi/edges_left
add wave -radix binary   /tb_apb_uart_spi/dut/u_spi/done
add wave -radix hex      /tb_apb_uart_spi/dut/u_spi/rx_data

configure wave -namecolwidth 340
configure wave -valuecolwidth 150
configure wave -justifyvalue left
configure wave -signalnamewidth 1
configure wave -rowmargin 16
configure wave -childrowmargin 6
configure wave -timelineunits ns
wave zoom range 466860ns 467860ns
