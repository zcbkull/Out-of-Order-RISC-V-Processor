module mult
import rv32im_types::*;
#(
    parameter A_width = 33,
    parameter B_width = 33
) (
    input  logic        clk,
    input  logic        rst,
    input logic flush,
    input  logic        in_valid,
    output  logic       in_ready,
    input  logic        out_ready,

    input  renamed_inst_t inst_in,
    input  logic [31:0] rs1_v,
    input  logic [31:0] rs2_v,

    output common_data_bus_t cdb_out
);

logic [32:0] a, b;
logic [65:0] mult_result;
mult_stage_t stage_0, stage_1, stage_2, stage_3; //tracks the instruction through the 4 cycle multiplier

common_data_bus_t raw_cdb;
logic mult_busy;
logic mult_accept;

assign in_ready = !flush && !mult_busy;
assign mult_accept = in_valid && in_ready;

mult_pipe mul_u (
    .clk     (clk),
    .a       (a),
    .b       (b),
    .product (mult_result)
);

always_comb begin
    a = {1'b0, rs1_v};
    b = {1'b0, rs2_v};

    raw_cdb = '0;
    raw_cdb.valid = stage_3.valid;
    raw_cdb.phys_reg = stage_3.prd;
    raw_cdb.rob_idx = stage_3.rob_idx;
    raw_cdb.writes_rd = stage_3.writes_rd;

    //decide input signs
    unique case (inst_in.opcode)
        //unsigned (sign doesn't matter for lower 32b)
        MUL: begin
            a = {1'b0, rs1_v};
            b = {1'b0, rs2_v};
        end
        //signed
        MULH: begin
            a = {rs1_v[31], rs1_v};
            b = {rs2_v[31], rs2_v};
        end
        //signed - unsigned
        MULHSU: begin
            a = {rs1_v[31], rs1_v};
            b = {1'b0, rs2_v};
        end
        //unsigned
        MULHU: begin
            a = {1'b0, rs1_v};
            b = {1'b0, rs2_v};
        end
        default: ;
    endcase

    //decide output bits
    unique case (stage_3.opcode)
        //lower 32b
        MUL: begin
            raw_cdb.data = mult_result[31:0];
        end
        //upper 32b
        MULH: begin
            raw_cdb.data = mult_result[63:32];
        end
        //upper 32b
        MULHSU: begin
            raw_cdb.data = mult_result[63:32];
        end
        //upper 32b
        MULHU: begin
            raw_cdb.data = mult_result[63:32];
        end
        default: ;
    endcase
end

always_ff @(posedge clk) begin
    if (rst || flush) begin
        stage_0 <= '0;
        stage_1 <= '0;
        stage_2 <= '0;
        stage_3 <= '0;
        mult_busy <= 1'b0;
        cdb_out <= '0;
    end
    else begin
        //update mult pipeline regs
        stage_0.valid <= mult_accept;
        stage_0.opcode <= inst_in.opcode;
        stage_0.prd <= inst_in.prd;
        stage_0.rob_idx <= inst_in.rob_idx;
        stage_0.writes_rd <= inst_in.writes_rd;

        stage_1 <= stage_0;
        stage_2 <= stage_1;
        stage_3 <= stage_2;

        //mult is currently doing operation don't send in another mult operation
        if (mult_accept) begin
            mult_busy <= 1'b1;
        end
        //pipeline produces a result
        if (raw_cdb.valid) begin
            cdb_out <= raw_cdb;
        end
        //arbiter accepts packet
        if (cdb_out.valid && out_ready) begin
            cdb_out <= '0;
            mult_busy <= 1'b0;
        end
    end
end

endmodule
