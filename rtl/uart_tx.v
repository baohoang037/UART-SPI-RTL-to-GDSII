// uart_tx: sends one byte as 8N1 (1 start bit, 8 data bits LSB first,
// no parity, 1 stop bit). tick16 pulses 16 times per bit, so each bit is
// held for 16 ticks. The line idles high.
module uart_tx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick16,   // 16 x baud rate
    input  wire       start,    // load data when idle (give it on a tick16)
    input  wire [7:0] data,
    output wire       tx,       // serial output
    output wire       busy
);
    reg [9:0] shreg;            // {stop, data[7:0], start}, shifted out from bit 0
    reg [3:0] bits_left;        // bits still to send (10 per frame)
    reg [3:0] tick_cnt;         // counts 16 ticks per bit

    assign busy = (bits_left != 0);
    assign tx   = shreg[0];     // straight from a flip-flop: no glitches

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shreg     <= 10'h3FF;   // all ones: the line idles high
            bits_left <= 0;
            tick_cnt  <= 0;
        end else if (!busy) begin
            if (start) begin
                shreg     <= {1'b1, data, 1'b0};
                bits_left <= 4'd10;
                tick_cnt  <= 0;
            end
        end else if (tick16) begin
            if (tick_cnt == 4'd15) begin
                tick_cnt  <= 0;
                shreg     <= {1'b1, shreg[9:1]};  // next bit; fill with idle ones
                bits_left <= bits_left - 1'b1;
            end else begin
                tick_cnt <= tick_cnt + 1'b1;
            end
        end
    end
endmodule
