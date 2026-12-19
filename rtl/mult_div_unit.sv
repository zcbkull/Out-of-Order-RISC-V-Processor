module mult_div_unit
import rv32im_types::*;
(
    input logic clk,
    input logic rst,
    input logic flush,
    input logic in_valid,
    output logic in_ready,
    input renamed_inst_t inst_in,
    input logic [31:0] rs1_v,
    input logic [31:0] rs2_v,
 
    output common_data_bus_t cdb_out,
    input logic out_ready
);
 
    logic is_mul, is_div;
    logic mul_in_ready, div_in_ready;
    logic mul_out_ready, div_out_ready;
    common_data_bus_t mul_cdb, div_cdb;
 
    typedef enum logic [1:0] {
        OP_NONE, //not to get confused with MUL and DIV in cpu file
        OP_MUL,
        OP_DIV
    } op_state_t;
 
    op_state_t curr_op, held_op;
 
    always_comb begin
        is_mul = 1'b0;
        is_div = 1'b0;
 
        if (inst_in.opcode == MUL || inst_in.opcode == MULH || inst_in.opcode == MULHSU || inst_in.opcode == MULHU) begin
            is_mul = 1'b1;
        end
        else if (inst_in.opcode == DIV || inst_in.opcode == DIVU || inst_in.opcode == REM || inst_in.opcode == REMU) begin
            is_div = 1'b1;
        end
    end
 
    assign in_ready = mul_in_ready && div_in_ready; 
 
    mult mult_i (
        .clk(clk),
        .rst(rst),
        .flush(flush),
        .in_valid(in_valid && is_mul),
        .in_ready(mul_in_ready),
        .out_ready(mul_out_ready),
        .inst_in(inst_in),
        .rs1_v(rs1_v),
        .rs2_v(rs2_v),
        .cdb_out(mul_cdb)
    );
 
    divider div_i (
        .clk(clk),
        .rst(rst),
        .flush(flush),
        .in_valid(in_valid && is_div),
        .in_ready(div_in_ready),
        .out_ready(div_out_ready),
        .inst_in(inst_in),
        .rs1_v(rs1_v),
        .rs2_v(rs2_v),
        .cdb_out(div_cdb)
    );
 
    common_data_bus_t cdb_q; // reg to hold the databus entries
    logic take;  //output is ready
    logic pick_mul; //give multiplication priority 

    assign take = !cdb_q.valid || out_ready;
    assign pick_mul = mul_cdb.valid;
    assign mul_out_ready = take && pick_mul;
    assign div_out_ready = take && !pick_mul && div_cdb.valid;

 
    always_ff @(posedge clk) begin
        if (rst || flush) begin
            cdb_q <= '0;
        end else if (take) begin
            cdb_q <= pick_mul ? mul_cdb : div_cdb;
        end
    end

    assign cdb_out = cdb_q;
 
endmodule