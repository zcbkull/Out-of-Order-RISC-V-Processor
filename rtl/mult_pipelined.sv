module mult_pipe (
    input logic  clk,

    input logic [32:0] a, //operands already sign/zero extended to 33 bits by mult
    input logic [32:0] b,

    output logic [65:0] product
);

//4 cycle signed multiplier, split up so no stage has a long carry chain
//A = a_hi * 2^16 + a_lo where a_hi is the signed top 17 bits and a_lo is the unsigned bottom 16 bits

logic [32:0] a_reg, b_reg; 

logic [31:0] pp_ll; 
logic signed [33:0] pp_lh;
logic signed [33:0] pp_hl;
logic signed [33:0] pp_hh;
logic [33:0] pp_lh_u, pp_hl_u; //unsigned copies so the low bits can be selected

assign pp_lh_u = $unsigned(pp_lh);
assign pp_hl_u = $unsigned(pp_hl);

logic [33:0] low_sum; 
logic signed [35:0] high_sum; 

always_ff @(posedge clk) begin
    a_reg <= a;
    b_reg <= b;

    pp_ll <= 32'(a_reg[15:0] * b_reg[15:0]); //changed all of these to avoid size warnings
    pp_lh <= 34'($signed({1'b0, a_reg[15:0]}) * $signed(b_reg[32:16]));
    pp_hl <= 34'($signed(a_reg[32:16]) * $signed({1'b0, b_reg[15:0]}));
    pp_hh <= 34'($signed(a_reg[32:16]) * $signed(b_reg[32:16]));

    //middle products are shifted by 16, so their bottom halves go in the low sum and top halves in the high sum
    low_sum  <= {2'b0, pp_ll} + {2'b0, pp_lh_u[15:0], 16'b0} + {2'b0, pp_hl_u[15:0], 16'b0};
    high_sum <= 36'(pp_hh) + 36'(pp_lh >>> 16) + 36'(pp_hl >>> 16);

    //add the carry from the low sum into the high half
    product <= {34'(high_sum + $signed({34'b0, low_sum[33:32]})), low_sum[31:0]};
end

endmodule
