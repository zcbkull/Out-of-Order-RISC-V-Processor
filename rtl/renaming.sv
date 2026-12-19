module renaming
import rv32im_types::*;
(
    input logic clk,
    input logic rst,
    input logic flush,
    input phys_reg_index_t committed_reg_map[num_arch_reg],

    // From Decode
    input  decode_reg_t decode_info,
    input  logic        decode_valid,
    output logic        dispatch, //could be used to advance pipeline (fifo_rd_en) idk tho

    // ROB
    input  logic        rob_full,
    input  rob_index_t  rob_alloc_idx, //returned idx for new entry
    output logic        rob_allocate, //signal to allocate new entry
    output rob_dispatch_information_t rob_info, //actual rob entry info

    // Instruction Queues
    input  logic alu_iq_full,
    input  logic mul_iq_full, //can add more as we make more functional units seperations
    input  logic branch_iq_full,
    input  logic mem_iq_full,

    output logic alu_iq_push,
    output logic mul_iq_push,
    output logic branch_iq_push,
    output logic mem_iq_push,
    output renamed_inst_t renamed_inst,

    // LSQ 
    input  logic       lsq_full,
    input  lsq_index_t lsq_alloc_idx,

    // Physical Register File
    output phys_reg_index_t prs1, //decode.rs1 -> RAT -> prs1
    output phys_reg_index_t prs2,
    input  phys_reg_entry_t src1, //prs1 -> src1 (data+ready)
    input  phys_reg_entry_t src2,

    output logic            prf_allocate,
    output phys_reg_index_t prf_alloc_idx,

    // From Commit (recycle old physical registers)
    input logic            free_old_reg,
    input phys_reg_index_t old_phys_reg,

    //early mispredictions logic
    input logic dispatch_stall


);

logic free_list_empty;
logic free_list_full;
phys_reg_index_t free_phys_reg;
phys_reg_index_t old_prd;
 
//Dispatch does 5 things on the next rising clk:
//  -RAT maps new rd
//  -ROB allocates new entry
//  -PRF marks prd ready to 0
//  -Free_list pops the head of freelist
//  -Push renamed_inst to proper IQ
logic rename_ready;
logic needs_phys_reg;
logic is_mul;
logic is_branch;
logic is_load;
logic is_store;
logic is_memory;
logic selected_iq_full;
assign is_branch = (decode_info.instr_type == BRANCH_T) ||
                   (decode_info.instr_type == JAL_T) ||
                   (decode_info.instr_type == JALR_T);
// assign selected_iq_full = is_branch ? branch_iq_full : is_mul ? mul_iq_full : alu_iq_full;
always_comb begin
    if (is_memory) selected_iq_full = mem_iq_full;
    else if (is_branch) selected_iq_full = branch_iq_full;
    else if (is_mul) selected_iq_full = mul_iq_full;
    else selected_iq_full = alu_iq_full;
end

assign needs_phys_reg = decode_info.regf_we;

assign is_load = (decode_info.opcode == LB) ||
                 (decode_info.opcode == LBU) ||
                 (decode_info.opcode == LH) ||
                 (decode_info.opcode == LHU) ||
                 (decode_info.opcode == LW);

assign is_store = (decode_info.opcode == SB) ||
                  (decode_info.opcode == SH) ||
                  (decode_info.opcode == SW);

assign is_memory = is_load || is_store;


assign rename_ready = !dispatch_stall && !rst && !flush && !rob_full && !selected_iq_full && (!needs_phys_reg || !free_list_empty) && (!is_memory || !lsq_full);
assign dispatch = decode_valid && rename_ready;

assign rob_allocate = dispatch;
assign prf_allocate = dispatch && needs_phys_reg;
assign prf_alloc_idx = free_phys_reg;
assign alu_iq_push = dispatch && !is_mul && !is_branch && !is_memory;
assign mul_iq_push = dispatch && is_mul;
assign branch_iq_push = dispatch && is_branch;
assign mem_iq_push = dispatch && is_memory;


always_comb begin //construct new ROB entry
    rob_info = '0;

    rob_info.instr_type = decode_info.instr_type;

    rob_info.writes_rd = needs_phys_reg;
    rob_info.arch_rd = decode_info.rd_s;
    rob_info.phys_rd = needs_phys_reg ? free_phys_reg : '0;
    rob_info.old_phys_rd = needs_phys_reg ? old_prd : '0;
    rob_info.pc = decode_info.pc;
    rob_info.instr = decode_info.instr;
    rob_info.arch_rs1 = decode_info.rs1_used ? decode_info.rs1_s : '0;
    rob_info.arch_rs2 = decode_info.rs2_used ? decode_info.rs2_s : '0;
    rob_info.predicted_next_pc = decode_info.predicted_next_pc;
    rob_info.pht_index = decode_info.pht_index;
    rob_info.ras_ptr = decode_info.ras_ptr;
end

always_comb begin //Construct new renamed_inst
    renamed_inst = '0;

    renamed_inst.opcode = decode_info.opcode;
    renamed_inst.pc = decode_info.pc;
    renamed_inst.instr = decode_info.instr;
    renamed_inst.instr_type = decode_info.instr_type;
    renamed_inst.imm = decode_info.imm;

    renamed_inst.rs1_used = decode_info.rs1_used;
    renamed_inst.rs2_used = decode_info.rs2_used;

    renamed_inst.prs1 = prs1; //renamed src index
    renamed_inst.prs2 = prs2;
    renamed_inst.prd = needs_phys_reg ? free_phys_reg : '0;

    // Current snapshot of values (could be garbage if ready=0)
    //IQ reads the CDB and updates any regs once ready (updates its copy which is this renamed_inst struct)
    //The PRF also reads the CDB and updates the ready bit so that future renaming stages see that the reg is ready
    
    // data should come later this will make our cpu really poor performance wise
    
    // renamed_inst.src1_data = src1.data; 
    // renamed_inst.src2_data = src2.data;

    renamed_inst.prs1_ready = !decode_info.rs1_used || src1.ready;
    renamed_inst.prs2_ready = !decode_info.rs2_used || src2.ready;

    renamed_inst.writes_rd = needs_phys_reg;
    renamed_inst.rob_idx   = rob_alloc_idx;

    renamed_inst.lsq_idx = is_memory ? lsq_alloc_idx : '0;
end


// Determine the execution unit
always_comb begin
    is_mul = 1'b0;

    case (decode_info.opcode)
        MUL, MULH, MULHSU, MULHU,
        DIV, DIVU, REM, REMU:
            is_mul = 1'b1;

        default: ;
    endcase
end


rat rat(
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .committed_reg_map(committed_reg_map),
    .rs1(decode_info.rs1_s),
    .rs2(decode_info.rs2_s),
    .rd(decode_info.rd_s),
    .allocate(dispatch && needs_phys_reg),
    .new_prd(free_phys_reg), //from freelist
    .prs1(prs1), //sends to PRF so that src1 holds value of prs1
    .prs2(prs2),
    .old_prd(old_prd)
);

free_list free_list(
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .committed_reg_map(committed_reg_map),
    .pop(dispatch && needs_phys_reg), //take away a phy reg from free list
    .push(free_old_reg), //return a phy reg to free list
    .push_phys_reg(old_phys_reg),
    .free_phys_reg(free_phys_reg),
    .empty(free_list_empty),
    .full(free_list_full)
);

endmodule