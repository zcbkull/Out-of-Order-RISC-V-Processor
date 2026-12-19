module decode 
import rv32im_types::*;
(
    input  logic [31:0]  pc,
    input  logic [31:0]  instr,
    input  logic [9:0]  pht_idx,
    input  logic [31:0] pred_pc,
    output decode_reg_t  decode_reg
);

logic   [6:0]   opcode;
logic   [6:0]   funct7;
logic   [2:0]   funct3;
logic   [4:0]   rs1_s, rs2_s, rd_s;

logic   [31:0]  i_imm;
logic   [31:0]  s_imm;
logic   [31:0]  b_imm;
logic   [31:0]  u_imm;
logic   [31:0]  j_imm;

assign opcode = instr[6:0];
assign funct3 = instr[14:12];
assign funct7 = instr[31:25];
assign i_imm = {{21{instr[31]}}, instr[30:20]};
assign s_imm = {{21{instr[31]}}, instr[30:25], instr[11:7]};
assign b_imm = {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0};
assign u_imm = {instr[31:12], 12'h000};
assign j_imm = {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0};
assign rs1_s = instr[19:15];
assign rs2_s = instr[24:20];
assign rd_s = instr[11:7];

always_comb begin
    decode_reg = '0;
    decode_reg.pc = pc;
    decode_reg.instr = instr;
    decode_reg.opcode = INVALID;

    decode_reg.pht_index = pht_idx;
    decode_reg.predicted_next_pc = pred_pc;

    unique case (opcode)
        op_b_lui: begin
            decode_reg.opcode = LUI;
            decode_reg.rd_s = rd_s;
            decode_reg.imm = u_imm;
            decode_reg.regf_we = (rd_s != 5'd0);
            decode_reg.instr_type = ALU_T;
        end
        op_b_auipc: begin
            decode_reg.opcode = AUIPC;
            decode_reg.rd_s = rd_s;
            decode_reg.imm = u_imm;
            decode_reg.regf_we = (rd_s != 5'd0);
            decode_reg.instr_type = ALU_T;
        end
        op_b_jal: begin
            decode_reg.opcode = JAL;
            decode_reg.rd_s = rd_s;
            decode_reg.imm = j_imm;
            decode_reg.regf_we = (rd_s != 5'd0);
            decode_reg.instr_type = JAL_T;
        end
        op_b_jalr: begin
            decode_reg.opcode = JALR;
            decode_reg.rs1_s = rs1_s;
            decode_reg.rs1_used = 1'b1;
            decode_reg.rd_s = rd_s;
            decode_reg.imm = i_imm;
            decode_reg.regf_we = (rd_s != 5'd0);
            decode_reg.instr_type = JALR_T;
        end
        op_b_br: begin
            unique case (funct3)
                branch_f3_beq: decode_reg.opcode = BEQ;
                branch_f3_bne: decode_reg.opcode = BNE;
                branch_f3_blt: decode_reg.opcode = BLT;
                branch_f3_bge: decode_reg.opcode = BGE;
                branch_f3_bltu: decode_reg.opcode = BLTU;
                branch_f3_bgeu: decode_reg.opcode = BGEU;
                default : decode_reg.opcode = INVALID;
            endcase

            decode_reg.rs1_s = rs1_s;
            decode_reg.rs2_s = rs2_s;
            decode_reg.rs1_used = 1'b1;
            decode_reg.rs2_used = 1'b1;
            decode_reg.imm = b_imm;
            decode_reg.instr_type = BRANCH_T;
        end
        op_b_load: begin
            unique case (funct3)
                load_f3_lb: decode_reg.opcode = LB;
                load_f3_lh: decode_reg.opcode = LH;
                load_f3_lw: decode_reg.opcode = LW;
                load_f3_lbu: decode_reg.opcode = LBU;
                load_f3_lhu: decode_reg.opcode = LHU;
                default : decode_reg.opcode = INVALID;
            endcase

            decode_reg.rs1_s = rs1_s;
            decode_reg.rs1_used = 1'b1;
            decode_reg.rd_s = rd_s;
            decode_reg.imm = i_imm;
            decode_reg.regf_we = (rd_s != 5'd0);
            decode_reg.instr_type = LOAD_T;
        end
        op_b_store: begin
            unique case (funct3)
                store_f3_sb: decode_reg.opcode = SB;
                store_f3_sh: decode_reg.opcode = SH;
                store_f3_sw: decode_reg.opcode = SW;
                default : decode_reg.opcode = INVALID;
            endcase
            decode_reg.rs1_s = rs1_s;
            decode_reg.rs2_s = rs2_s;
            decode_reg.rs1_used = 1'b1;
            decode_reg.rs2_used = 1'b1;     
            decode_reg.imm = s_imm;
            decode_reg.instr_type = STORE_T;
        end
        op_b_imm: begin
            unique case (funct3)
                arith_f3_add: decode_reg.opcode = ADDI;
                arith_f3_slt: decode_reg.opcode = SLTI;
                arith_f3_sltu: decode_reg.opcode = SLTIU;
                arith_f3_xor: decode_reg.opcode = XORI;
                arith_f3_or: decode_reg.opcode = ORI;
                arith_f3_and: decode_reg.opcode = ANDI;
                arith_f3_sll: begin
                    if (funct7 == base) begin
                        decode_reg.opcode = SLLI;
                    end
                end
                arith_f3_sr: begin
                    unique case (funct7)
                        base: decode_reg.opcode = SRLI;
                        variant: decode_reg.opcode = SRAI;
                        default: decode_reg.opcode = INVALID;
                    endcase
                end
                default: decode_reg.opcode = INVALID;
            endcase
            decode_reg.rs1_s = rs1_s;
            decode_reg.rs1_used = 1'b1;
            decode_reg.rd_s = rd_s;
            decode_reg.imm = i_imm;
            decode_reg.regf_we = (rd_s != 5'd0);
            decode_reg.instr_type = ALU_T;
        end
        op_b_reg: begin
            if (funct7 == mult) begin
                unique case (funct3)
                    mult_f3_mul: decode_reg.opcode = MUL;
                    mult_f3_mulh: decode_reg.opcode = MULH;
                    mult_f3_mulhsu: decode_reg.opcode = MULHSU;
                    mult_f3_mulhu: decode_reg.opcode = MULHU;
                    mult_f3_div: decode_reg.opcode = DIV;
                    mult_f3_divu: decode_reg.opcode = DIVU;
                    mult_f3_rem: decode_reg.opcode = REM;
                    mult_f3_remu: decode_reg.opcode = REMU;
                    default : decode_reg.opcode = INVALID;
                endcase
                decode_reg.instr_type = MUL_DIV_T;
            end
            else begin
                unique case (funct3)
                    arith_f3_add: begin
                        if (funct7 == base) begin
                            decode_reg.opcode = ADD;
                        end
                        else begin
                            decode_reg.opcode = SUB;
                        end
                    end
                    arith_f3_sll: decode_reg.opcode = SLL;
                    arith_f3_slt: decode_reg.opcode = SLT;
                    arith_f3_sltu: decode_reg.opcode = SLTU;
                    arith_f3_xor: decode_reg.opcode = XOR;
                    arith_f3_sr: begin
                        if (funct7 == base) begin
                            decode_reg.opcode = SRL;
                        end
                        else begin
                            decode_reg.opcode = SRA;
                        end
                    end
                    arith_f3_or: decode_reg.opcode = OR;
                    arith_f3_and: decode_reg.opcode = AND;
                    default : decode_reg.opcode = INVALID;
                endcase
                decode_reg.instr_type = ALU_T;
            end
            decode_reg.rs1_s = rs1_s;
            decode_reg.rs2_s = rs2_s;
            decode_reg.rs1_used = 1'b1;
            decode_reg.rs2_used = 1'b1;     
            decode_reg.rd_s = rd_s;
            decode_reg.regf_we = (rd_s != 5'd0);
        end
        default: ;
    endcase
end
endmodule