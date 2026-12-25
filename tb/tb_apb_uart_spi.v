// Self-checking testbench for apb_uart_spi.
// A "CPU" (the apb_write / apb_read tasks) drives the APB bus, the UART pins
// are wired back to each other, and a small SPI device model answers the
// SPI master. Every check prints PASS or FAIL; the last line is the summary.
`timescale 1ns/1ps
module tb_apb_uart_spi;
    reg         clk = 0, rst_n = 0;
    reg         psel = 0, penable = 0, pwrite = 0;
    reg  [4:0]  paddr = 0;
    reg  [31:0] pwdata = 0;
    wire [31:0] prdata;
    wire        pready, pslverr, uart_txd, spi_sclk, spi_mosi, spi_cs_n, irq;
    wire        spi_miso;

    always #10 clk = ~clk;      // 50 MHz

    // UART wiring: TX loops back to RX, unless the test drives RX itself
    reg  ext_mode = 0, ext_rx = 1;
    wire uart_rxd = ext_mode ? ext_rx : uart_txd;

    apb_uart_spi dut (
        .pclk(clk), .presetn(rst_n),
        .psel(psel), .penable(penable), .pwrite(pwrite), .paddr(paddr),
        .pwdata(pwdata), .prdata(prdata), .pready(pready), .pslverr(pslverr),
        .uart_txd(uart_txd), .uart_rxd(uart_rxd),
        .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .spi_cs_n(spi_cs_n), .irq(irq));

    // ---------------- SPI device model ----------------
    reg       s_cpol = 0, s_cpha = 0;
    reg [7:0] s_reply = 0, s_tx = 0, s_rx = 0;
    reg       s_miso = 0;
    assign spi_miso = s_miso;
    always @(negedge spi_cs_n) begin
        s_tx = s_reply; s_rx = 0;
        if (!s_cpha) begin s_miso = s_tx[7]; s_tx = s_tx << 1; end
    end
    always @(spi_sclk) if (!spi_cs_n) begin
        if ((spi_sclk != s_cpol) ^ s_cpha)          // the sample edge
            s_rx = {s_rx[6:0], spi_mosi};
        else begin                                  // the change edge
            s_miso = s_tx[7]; s_tx = s_tx << 1;
        end
    end

    // ---------------- APB "CPU" ----------------
    task apb_write(input [4:0] a, input [31:0] d);
        begin
            @(posedge clk) begin psel <= 1; penable <= 0; pwrite <= 1; paddr <= a; pwdata <= d; end
            @(posedge clk) penable <= 1;
            @(posedge clk) begin psel <= 0; penable <= 0; end
        end
    endtask
    task apb_read(input [4:0] a, output [31:0] d);
        begin
            @(posedge clk) begin psel <= 1; penable <= 0; pwrite <= 0; paddr <= a; end
            @(posedge clk) penable <= 1;
            @(negedge clk) d = prdata;
            @(posedge clk) begin psel <= 0; penable <= 0; end
        end
    endtask

    integer pass = 0, fail = 0;
    task check(input [8*40-1:0] name, input [31:0] got, input [31:0] exp);
        begin
            if (got === exp) begin pass = pass + 1; $display("PASS  %0s = 0x%0h", name, got); end
            else begin fail = fail + 1; $display("FAIL  %0s = 0x%0h, expected 0x%0h", name, got, exp); end
        end
    endtask

    // send one UART frame on the RX pin ourselves (bit = 16 x div clocks)
    task uart_drive(input [7:0] b, input stop_bit, input integer div);
        integer i;
        begin
            ext_rx = 0; repeat (16*div) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin ext_rx = b[i]; repeat (16*div) @(posedge clk); end
            ext_rx = stop_bit; repeat (16*div) @(posedge clk);
            ext_rx = 1; repeat (16*div) @(posedge clk);
        end
    endtask

    task wait_uart_idle;
        reg [31:0] s;
        begin
            s = 0;
            while (!(s[1] && !s[4])) apb_read(5'h04, s);   // tx_empty and not tx_busy
            repeat (16*40) @(posedge clk);                 // let the last byte arrive
        end
    endtask

    reg  [31:0] r;
    real t0, t1;
    integer i, m;

    initial begin
        $dumpfile("tb.vcd");
        $dumpvars(0, tb_apb_uart_spi);
        repeat (3) @(posedge clk);
        rst_n = 1;

        $display("--- Test 1: values after reset");
        apb_read(5'h04, r); check("UART_STAT", r, 32'h06);   // tx_empty, rx_empty
        apb_read(5'h08, r); check("UART_BAUD", r, 27);
        apb_read(5'h10, r); check("SPI_CTRL", r, 32'h400);    // cs_n high
        apb_read(5'h18, r); check("SPI_STAT", r, 0);
        check("uart_txd idles high", uart_txd, 1);
        check("spi_cs_n idles high", spi_cs_n, 1);

        $display("--- Test 2: UART at 115200 baud, TX wired to RX");
        apb_write(5'h00, 8'h55);
        @(negedge uart_txd) t0 = $realtime;
        @(posedge uart_txd) t1 = $realtime;
        $display("      start bit lasted %0.0f ns (16 x 27 x 20 ns = 8640 ns)", t1 - t0);
        check("start bit width ns", t1 - t0, 8640);
        apb_write(5'h00, "H"); apb_write(5'h00, "i"); apb_write(5'h00, "!");
        wait_uart_idle;
        apb_read(5'h00, r); check("RX byte 1", r, 8'h55);
        apb_read(5'h00, r); check("RX byte 2 'H'", r, "H");
        apb_read(5'h00, r); check("RX byte 3 'i'", r, "i");
        apb_read(5'h00, r); check("RX byte 4 '!'", r, "!");
        apb_read(5'h04, r); check("rx_empty again", r[2], 1);

        $display("--- Test 3: FIFOs fill up, overrun is flagged");
        apb_write(5'h08, 2);                                   // fast baud for simulation
        for (i = 0; i < 9; i = i + 1) apb_write(5'h00, 8'h30 + i);
        apb_read(5'h04, r); check("tx_full after 9 writes", r[0], 1);
        wait_uart_idle;
        apb_read(5'h04, r);
        check("rx_full", r[3], 1);
        check("rx_overrun (9th byte lost)", r[6], 1);
        for (i = 0; i < 8; i = i + 1) begin apb_read(5'h00, r); check("RX FIFO entry", r, 8'h30 + i); end
        apb_write(5'h04, 32'h40);                              // write 1 to clear
        apb_read(5'h04, r); check("overrun cleared", r[6], 0);

        $display("--- Test 4: internal loopback, RX pin ignored");
        ext_mode = 1; ext_rx = 1;
        apb_write(5'h0C, 5'h10);
        apb_write(5'h00, 8'hA7);
        wait_uart_idle;
        apb_read(5'h00, r); check("loopback byte", r, 8'hA7);
        apb_write(5'h0C, 0);

        $display("--- Test 5: a broken frame sets frame_err and the interrupt");
        apb_write(5'h0C, 5'h08);                               // irq on uart error
        check("irq low before", irq, 0);
        uart_drive(8'h5A, 1'b0, 2);                            // stop bit = 0
        apb_read(5'h04, r); check("frame_err", r[5], 1);
        check("irq high", irq, 1);
        apb_read(5'h00, r);                                    // drop the bad byte
        apb_write(5'h04, 32'h20);
        apb_read(5'h04, r); check("frame_err cleared", r[5], 0);
        check("irq low after clear", irq, 0);
        uart_drive(8'hC3, 1'b1, 2);                            // a good frame
        apb_read(5'h00, r); check("good frame after error", r, 8'hC3);
        apb_write(5'h0C, 0); ext_mode = 0;

        $display("--- Test 6: SPI in all four modes");
        for (m = 0; m < 4; m = m + 1) begin
            s_cpol = m[1]; s_cpha = m[0];                      // mode = {CPOL, CPHA}
            s_reply = 8'hA5 ^ m;
            apb_write(5'h10, {21'd0, 1'b1, m[0], m[1], 8'd1}); // cs_n=1, cpha, cpol, div=1
            repeat (2) @(posedge clk);
            check("SCLK idle level = CPOL", spi_sclk, m[1]);
            apb_write(5'h10, {21'd0, 1'b0, m[0], m[1], 8'd1}); // select the device
            apb_write(5'h14, 8'h3C + m);
            r = 1; while (r[0]) apb_read(5'h18, r);            // wait while busy
            check("SPI done flag", r[1], 1);
            apb_read(5'h14, r); check("SPI byte from device", r, 8'hA5 ^ m);
            check("SPI byte the device got", s_rx, 8'h3C + m);
            apb_write(5'h10, {21'd0, 1'b1, m[0], m[1], 8'd1}); // deselect
            apb_write(5'h18, 2);                               // clear done
        end

        $display("--- Test 7: SCLK frequency and the SPI interrupt");
        apb_write(5'h0C, 5'h04);                               // irq on spi done
        apb_write(5'h10, {21'd0, 1'b0, 1'b0, 1'b0, 8'd1});
        apb_write(5'h14, 8'hFF);
        @(posedge spi_sclk) t0 = $realtime;
        @(posedge spi_sclk) t1 = $realtime;
        check("SCLK period ns (div 1)", t1 - t0, 80);          // 2 x (1+1) x 20 ns
        @(posedge irq);
        check("irq on spi done", irq, 1);
        apb_write(5'h18, 2);
        @(negedge clk);
        check("irq cleared", irq, 0);

        $display("");
        $display("TESTS PASSED: %0d   FAILED: %0d", pass, fail);
        if (fail == 0) $display("ALL TESTS PASSED");
        $finish;
    end

    initial begin #20_000_000 $display("TIMEOUT"); $finish; end
endmodule
