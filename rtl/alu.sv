module alu 
import rv32im_types::*;
(   
    input                clk,
    input                rst,
    input logic flush,
    input                in_valid,
    input  renamed_inst_t inst_in,
    input  logic [31:0]  rs1_v, 
    input  logic [31:0]  rs2_v,

    output common_data_bus_t cdb_out,

    output logic in_ready,
    input  logic out_ready
);

logic [31:0] alu_out;

assign in_ready = (!cdb_out.valid || out_ready);

always_comb begin
    unique case (inst_in.opcode)
        ADD: alu_out = rs1_v + rs2_v;
        ADDI: alu_out = rs1_v + inst_in.imm;
        SUB: alu_out =  rs1_v - rs2_v;
        SLL: alu_out = rs1_v << rs2_v[4:0];
        SLLI: alu_out = rs1_v << inst_in.imm[4:0];
        SLT: alu_out = {31'b0, (signed'(rs1_v) < signed'(rs2_v))};
        SLTI: alu_out = {31'b0, (signed'(rs1_v) < signed'(inst_in.imm))};
        SLTU: alu_out = {31'b0, (rs1_v < rs2_v)};
        SLTIU: alu_out = {31'b0, (rs1_v < inst_in.imm)};
        XOR: alu_out = rs1_v ^ rs2_v;
        XORI: alu_out = rs1_v ^ inst_in.imm;
        SRL: alu_out = rs1_v >> rs2_v[4:0]; 
        SRLI: alu_out = rs1_v >> inst_in.imm[4:0];
        SRA: alu_out = unsigned'(signed'(rs1_v) >>> rs2_v[4:0]);
        SRAI: alu_out = unsigned'(signed'(rs1_v) >>> inst_in.imm[4:0]);
        AND: alu_out = rs1_v & rs2_v;
        ANDI: alu_out = rs1_v & inst_in.imm;
        OR: alu_out = rs1_v | rs2_v;
        ORI: alu_out = rs1_v | inst_in.imm;
        LUI: alu_out = inst_in.imm;
        AUIPC: alu_out = inst_in.pc + inst_in.imm;

        default: alu_out = '0;
    endcase
end

always_ff @(posedge clk) begin
    if (rst || flush) begin
        cdb_out <= '0;
    end 
    else if (in_ready) begin
        if (in_valid) begin
            cdb_out.valid <= 1'b1;
            cdb_out.writes_rd <= inst_in.writes_rd;
            cdb_out.phys_reg <= inst_in.prd;
            cdb_out.rob_idx <= inst_in.rob_idx;
            cdb_out.data <= alu_out;
            cdb_out.is_branch <= 1'b0;
            cdb_out.actual_taken <= '0;
            cdb_out.actual_next_pc <= '0;
        end
        else begin
            cdb_out <= '0;
        end
    end
end

endmodule