// spi_master: shifts one byte out on MOSI and one byte in from MISO,
// MSB first, in any of the four SPI modes:
//   CPOL = level of SCLK when idle,
//   CPHA = 0: sample on the first (leading) edge, change on the trailing edge;
//   CPHA = 1: change on the leading edge, sample on the trailing edge.
// SCLK toggles every (div + 1) clocks, so f_sclk = f_clk / (2 * (div + 1)).
// A byte takes 16 SCLK edges.
module spi_master (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       cpol,
    input  wire       cpha,
    input  wire [7:0] div,
    input  wire       start,       // begin a transfer when idle
    input  wire [7:0] tx_data,
    output reg  [7:0] rx_data,     // byte received in the last transfer
    output wire       busy,
    output reg        done,        // one-clock pulse at the end of a transfer
    output reg        sclk,
    output reg        mosi,
    input  wire       miso
);
    reg [7:0] clk_cnt;
    reg [4:0] edges_left;          // 16 edges per byte
    reg [7:0] tx_sh, rx_sh;

    assign busy = (edges_left != 0);

    wire       leading = ~edges_left[0];          // edges 16, 14, ... are leading
    wire       sample  = cpha ? ~leading : leading;
    wire [7:0] rx_next = sample ? {rx_sh[6:0], miso} : rx_sh;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            clk_cnt    <= 0;
            edges_left <= 0;
            tx_sh      <= 0;
            rx_sh      <= 0;
            rx_data    <= 0;
            done       <= 1'b0;
            sclk       <= 1'b0;
            mosi       <= 1'b0;
        end else begin
            done <= 1'b0;
            if (!busy) begin
                sclk <= cpol;                     // park at the idle level
                if (start) begin
                    edges_left <= 5'd16;
                    clk_cnt    <= div;
                    tx_sh      <= tx_data;
                    rx_sh      <= 0;
                    if (!cpha) mosi <= tx_data[7]; // CPHA 0: data before the first edge
                end
            end else if (clk_cnt != 0) begin
                clk_cnt <= clk_cnt - 1'b1;
            end else begin                        // time for the next SCLK edge
                clk_cnt    <= div;
                sclk       <= ~sclk;
                edges_left <= edges_left - 1'b1;
                rx_sh      <= rx_next;
                if (!sample) begin                // the "change" edge: next bit out
                    if (cpha) begin
                        mosi  <= tx_sh[7];
                        tx_sh <= {tx_sh[6:0], 1'b0};
                    end else begin
                        mosi  <= tx_sh[6];
                        tx_sh <= {tx_sh[6:0], 1'b0};
                    end
                end
                if (edges_left == 5'd1) begin     // that was the last edge
                    rx_data <= rx_next;
                    done    <= 1'b1;
                end
            end
        end
    end
endmodule
