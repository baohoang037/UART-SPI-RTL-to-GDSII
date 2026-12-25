// sp_fifo: a small synchronous FIFO (first in, first out).
// Writes go in at wr_ptr, reads come out at rd_ptr. One extra pointer bit
// tells "full" (pointers equal, wrapped once) from "empty" (pointers equal).
module sp_fifo #(
    parameter WIDTH = 8,
    parameter DEPTH_LOG2 = 3            // 2^3 = 8 entries
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             push,       // write din this cycle (ignored when full)
    input  wire [WIDTH-1:0] din,
    input  wire             pop,        // drop the oldest entry (ignored when empty)
    output wire [WIDTH-1:0] dout,       // oldest entry, valid when !empty
    output wire             full,
    output wire             empty
);
    localparam DEPTH = 1 << DEPTH_LOG2;

    reg [WIDTH-1:0]    mem [0:DEPTH-1];
    reg [DEPTH_LOG2:0] wr_ptr, rd_ptr;  // one bit wider than the address

    assign empty = (wr_ptr == rd_ptr);
    assign full  = (wr_ptr[DEPTH_LOG2] != rd_ptr[DEPTH_LOG2]) &&
                   (wr_ptr[DEPTH_LOG2-1:0] == rd_ptr[DEPTH_LOG2-1:0]);
    assign dout  = mem[rd_ptr[DEPTH_LOG2-1:0]];

    always @(posedge clk) begin
        if (push && !full)
            mem[wr_ptr[DEPTH_LOG2-1:0]] <= din;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
        end else begin
            if (push && !full) wr_ptr <= wr_ptr + 1'b1;
            if (pop && !empty) rd_ptr <= rd_ptr + 1'b1;
        end
    end
endmodule
