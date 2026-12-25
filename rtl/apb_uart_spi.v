// apb_uart_spi: a UART and an SPI master behind an AMBA APB slave port,
// the way peripherals sit in a real SoC. The CPU talks to it by reading
// and writing 32-bit registers:
//
//   0x00 UART_DATA   W: push a byte into the TX FIFO   R: pop a byte from the RX FIFO
//   0x04 UART_STAT   R: [0] tx_full [1] tx_empty [2] rx_empty [3] rx_full
//                       [4] tx_busy [5] frame_err [6] rx_overrun
//                    W: write 1 to bit 5 or 6 to clear it
//   0x08 UART_BAUD   [15:0] divisor = f_clk / (16 x baud). Reset: 27 (115200 baud at 50 MHz)
//   0x0C CTRL        [0] irq on rx data  [1] irq on tx empty  [2] irq on spi done
//                    [3] irq on uart error  [4] loopback (TX wired to RX inside)
//   0x10 SPI_CTRL    [7:0] div  [8] cpol  [9] cpha  [10] cs_n (reset 1: deselected)
//   0x14 SPI_DATA    W: start a transfer with this byte   R: last byte received
//   0x18 SPI_STAT    R: [0] busy [1] done (W: write 1 to bit 1 to clear it)
//
// APB timing: a transfer has a setup cycle (PSEL=1, PENABLE=0) and an
// access cycle (PSEL=1, PENABLE=1). We never wait, so PREADY is always 1.
module apb_uart_spi (
    input  wire        pclk,
    input  wire        presetn,
    // APB slave port
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [4:0]  paddr,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0] pwdata,          // only the low 16 bits are used
    /* verilator lint_on UNUSEDSIGNAL */
    output reg  [31:0] prdata,
    output wire        pready,
    output wire        pslverr,
    // UART pins
    output wire        uart_txd,
    input  wire        uart_rxd,
    // SPI pins
    output wire        spi_sclk,
    output wire        spi_mosi,
    input  wire        spi_miso,
    output wire        spi_cs_n,
    // interrupt to the CPU
    output wire        irq
);
    assign pready  = 1'b1;
    assign pslverr = 1'b0;

    wire wr = psel && penable &&  pwrite;   // access cycle of a write
    wire rd = psel && penable && !pwrite;   // access cycle of a read

    localparam A_UART_DATA = 5'h00, A_UART_STAT = 5'h04, A_UART_BAUD = 5'h08,
               A_CTRL      = 5'h0C, A_SPI_CTRL  = 5'h10, A_SPI_DATA  = 5'h14,
               A_SPI_STAT  = 5'h18;

    // ---------------- registers ----------------
    reg [15:0] baud_div;
    reg [4:0]  ctrl;
    reg [10:0] spi_ctrl;
    reg        frame_err, rx_overrun, spi_done_flag;

    // ---------------- baud tick: 16 pulses per bit ----------------
    reg  [15:0] baud_cnt;
    wire        tick16 = (baud_cnt == 0);
    always @(posedge pclk or negedge presetn) begin
        if (!presetn)    baud_cnt <= 0;
        else if (tick16) baud_cnt <= baud_div - 1'b1;
        else             baud_cnt <= baud_cnt - 1'b1;
    end

    // ---------------- UART transmit: FIFO -> uart_tx ----------------
    wire [7:0] txf_dout;
    wire       txf_full, txf_empty, tx_busy;
    // start a byte only on a tick, so every bit lasts exactly 16 ticks
    wire       tx_start = !tx_busy && !txf_empty && tick16;

    sp_fifo u_txf (
        .clk(pclk), .rst_n(presetn),
        .push(wr && paddr == A_UART_DATA), .din(pwdata[7:0]),
        .pop(tx_start), .dout(txf_dout), .full(txf_full), .empty(txf_empty));

    uart_tx u_tx (
        .clk(pclk), .rst_n(presetn), .tick16(tick16),
        .start(tx_start), .data(txf_dout), .tx(uart_txd), .busy(tx_busy));

    // ---------------- UART receive: uart_rx -> FIFO ----------------
    wire [7:0] rx_byte, rxf_dout;
    wire       rx_valid, rx_ferr, rxf_full, rxf_empty;
    wire       rx_in = ctrl[4] ? uart_txd : uart_rxd;   // loopback mux

    uart_rx u_rx (
        .clk(pclk), .rst_n(presetn), .tick16(tick16), .rx(rx_in),
        .data(rx_byte), .valid(rx_valid), .frame_err(rx_ferr));

    sp_fifo u_rxf (
        .clk(pclk), .rst_n(presetn),
        .push(rx_valid), .din(rx_byte),
        .pop(rd && paddr == A_UART_DATA), .dout(rxf_dout),
        .full(rxf_full), .empty(rxf_empty));

    // ---------------- SPI master ----------------
    wire [7:0] spi_rx;
    wire       spi_busy, spi_done;

    spi_master u_spi (
        .clk(pclk), .rst_n(presetn),
        .cpol(spi_ctrl[8]), .cpha(spi_ctrl[9]), .div(spi_ctrl[7:0]),
        .start(wr && paddr == A_SPI_DATA), .tx_data(pwdata[7:0]),
        .rx_data(spi_rx), .busy(spi_busy), .done(spi_done),
        .sclk(spi_sclk), .mosi(spi_mosi), .miso(spi_miso));

    assign spi_cs_n = spi_ctrl[10];

    // ---------------- register writes and sticky flags ----------------
    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            baud_div      <= 16'd27;
            ctrl          <= 0;
            spi_ctrl      <= 11'h400;   // cs_n = 1, mode 0, div 0
            frame_err     <= 1'b0;
            rx_overrun    <= 1'b0;
            spi_done_flag <= 1'b0;
        end else begin
            if (wr) case (paddr)
                A_UART_BAUD: baud_div <= pwdata[15:0];
                A_CTRL:      ctrl     <= pwdata[4:0];
                A_SPI_CTRL:  spi_ctrl <= pwdata[10:0];
                default: ;
            endcase
            // write 1 to clear; a new event in the same cycle wins
            if (wr && paddr == A_UART_STAT && pwdata[5]) frame_err     <= 1'b0;
            if (wr && paddr == A_UART_STAT && pwdata[6]) rx_overrun    <= 1'b0;
            if (wr && paddr == A_SPI_STAT  && pwdata[1]) spi_done_flag <= 1'b0;
            if (rx_valid && rx_ferr)  frame_err     <= 1'b1;
            if (rx_valid && rxf_full) rx_overrun    <= 1'b1;  // byte lost
            if (spi_done)             spi_done_flag <= 1'b1;
        end
    end

    // ---------------- register reads ----------------
    // done reads 1 from the same cycle busy drops (the pulse), then stays 1 (the flag)
    wire       spi_done_now = spi_done_flag || spi_done;
    wire [6:0] uart_stat = {rx_overrun, frame_err, tx_busy, rxf_full, rxf_empty, txf_empty, txf_full};

    always @(*) begin
        case (paddr)
            A_UART_DATA: prdata = {24'd0, rxf_dout};
            A_UART_STAT: prdata = {25'd0, uart_stat};
            A_UART_BAUD: prdata = {16'd0, baud_div};
            A_CTRL:      prdata = {27'd0, ctrl};
            A_SPI_CTRL:  prdata = {21'd0, spi_ctrl};
            A_SPI_DATA:  prdata = {24'd0, spi_rx};
            A_SPI_STAT:  prdata = {30'd0, spi_done_now, spi_busy};
            default:     prdata = 32'd0;
        endcase
    end

    // ---------------- interrupt ----------------
    assign irq = (ctrl[0] && !rxf_empty) ||
                 (ctrl[1] && txf_empty && !tx_busy) ||
                 (ctrl[2] && spi_done_now) ||
                 (ctrl[3] && (frame_err || rx_overrun));
endmodule
