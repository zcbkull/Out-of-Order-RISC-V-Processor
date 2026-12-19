module branch 
import rv32im_types::*;
(
    input  logic clk,
    input  logic rst,
    input logic flush,
    input  logic in_valid,
    output  logic in_ready,
    input  logic out_ready,

    input  renamed_inst_t inst_in,
    input  logic [31:0] rs1_v,
    input  logic [31:0] rs2_v,

    output logic actual_taken,
    output logic [31:0] actual_next_pc,
    output common_data_bus_t cdb_out  
);

logic branch_taken;
logic [31:0] branch_destination;
logic [31:0] next_pc;

assign in_ready = (!cdb_out.valid || out_ready);

always_comb begin
    branch_taken = 1'b0;
    branch_destination = inst_in.pc + inst_in.imm;
    unique case (inst_in.opcode)
        BEQ: begin
            branch_taken = (rs1_v == rs2_v);
        end 
        BNE: begin
            branch_taken = (rs1_v != rs2_v);
        end 
        BLT: begin
            branch_taken = ($signed(rs1_v) < $signed(rs2_v));
        end 
        BGE: begin
            branch_taken = ($signed(rs1_v) >= $signed(rs2_v));
        end 
        BLTU: begin
            branch_taken = (rs1_v < rs2_v);
        end 
        BGEU: begin
            branch_taken = (rs1_v >= rs2_v);
        end
        JAL: begin
            branch_taken = 1'b1;
        end
        JALR: begin
            branch_taken = 1'b1;
            branch_destination = (rs1_v + inst_in.imm) & 32'hFFFF_FFFE; //jalr clear bit 0
        end
        default: ;
    endcase

    next_pc = branch_taken ? branch_destination : (inst_in.pc + 32'd4);
end

always_ff @(posedge clk) begin
    if (rst||flush) begin
        cdb_out <= '0;
        actual_taken <= '0;
        actual_next_pc <= '0;
    end 
    else if (in_ready) begin
        if (in_valid) begin
            cdb_out.valid <= 1'b1;
            cdb_out.writes_rd <= inst_in.writes_rd;
            cdb_out.phys_reg <= inst_in.prd;
            cdb_out.rob_idx <= inst_in.rob_idx;
            cdb_out.data <= inst_in.writes_rd ? (inst_in.pc + 32'd4) : 32'd0;
            cdb_out.is_branch <= 1'b1;
            cdb_out.actual_taken <= branch_taken;
            cdb_out.actual_next_pc <= next_pc;
            actual_taken <= branch_taken;
            actual_next_pc <= next_pc;
        end
        else begin
            cdb_out <= '0;
            actual_taken <= 1'b0;
            actual_next_pc <= '0;
        end
    end
end

endmodule