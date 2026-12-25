// uart_rx: receives 8N1 bytes. The input is first passed through two
// flip-flops (a synchronizer), because it comes from outside the chip and
// is not aligned to our clock. A falling edge starts a frame; we check it
// again half a bit later (tick 8), then sample every bit in its middle.
module uart_rx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick16,
    input  wire       rx,          // serial input (asynchronous)
    output reg  [7:0] data,
    output reg        valid,       // one-clock pulse: data holds a new byte
    output reg        frame_err    // with valid: the stop bit was 0
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;

    reg       rx_meta, rx_s;       // two-flop synchronizer
    reg [1:0] state;
    reg [3:0] tick_cnt;
    reg [2:0] bit_idx;
    reg [7:0] shreg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_s    <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_s    <= rx_meta;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= IDLE;
            tick_cnt  <= 0;
            bit_idx   <= 0;
            shreg     <= 0;
            data      <= 0;
            valid     <= 1'b0;
            frame_err <= 1'b0;
        end else begin
            valid <= 1'b0;
            if (tick16) begin
                case (state)
                    IDLE: if (!rx_s) begin          // falling edge: maybe a start bit
                        state    <= START;
                        tick_cnt <= 0;
                    end
                    START: if (tick_cnt == 4'd7) begin  // middle of the start bit
                        tick_cnt <= 0;
                        bit_idx  <= 0;
                        state    <= rx_s ? IDLE : DATA; // high again: just a glitch
                    end else tick_cnt <= tick_cnt + 1'b1;
                    DATA: if (tick_cnt == 4'd15) begin  // middle of a data bit
                        tick_cnt <= 0;
                        shreg    <= {rx_s, shreg[7:1]}; // LSB arrives first
                        if (bit_idx == 3'd7) state <= STOP;
                        bit_idx  <= bit_idx + 1'b1;
                    end else tick_cnt <= tick_cnt + 1'b1;
                    STOP: if (tick_cnt == 4'd15) begin  // middle of the stop bit
                        state     <= IDLE;
                        data      <= shreg;
                        valid     <= 1'b1;
                        frame_err <= !rx_s;
                    end else tick_cnt <= tick_cnt + 1'b1;
                endcase
            end
        end
    end
endmodule
