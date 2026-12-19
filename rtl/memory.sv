module memory 
import rv32im_types::*;
(
    input  logic in_valid,
    output logic in_ready,
    input  renamed_inst_t inst_in,
    input  logic [31:0] rs1_v,
    input  logic [31:0] rs2_v,
 
    output logic out_valid,
    output lsq_index_t lsq_index,
    output logic [31:0] out_addr,
    output logic [31:0] out_data,
    output logic [3:0] out_byte_mask
);
 
logic is_store;
 
assign out_valid = in_valid;
assign in_ready = 1'b1; //preset high
 
assign is_store = (inst_in.opcode == SB) || (inst_in.opcode == SH) || (inst_in.opcode == SW);
assign lsq_index = inst_in.lsq_idx;
assign out_addr = rs1_v + inst_in.imm;
 
//moves stored data into the correct position on data bus
assign out_data = is_store ? (rs2_v << {out_addr[1:0], 3'b000}) : 32'b0; 
 
always_comb begin
    out_byte_mask = 4'b0000;
    unique case (inst_in.opcode)
        LB: out_byte_mask = 4'b0001 << out_addr[1:0];
        LBU: out_byte_mask = 4'b0001 << out_addr[1:0];
        SB: out_byte_mask = 4'b0001 << out_addr[1:0];
        LH: out_byte_mask = 4'b0011 << out_addr[1:0];
        LHU: out_byte_mask = 4'b0011 << out_addr[1:0]; 
        SH: out_byte_mask = 4'b0011 << out_addr[1:0];
        LW: out_byte_mask = 4'b1111;
        SW: out_byte_mask = 4'b1111;
        default: ;
    endcase
end
 
 
endmodule