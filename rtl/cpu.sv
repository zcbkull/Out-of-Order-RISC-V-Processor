module cpu
import rv32im_types::*;
(
    input   logic               clk,
    input   logic               rst,

    output  logic   [31:0]      dram_addr,
    output  logic               dram_read,
    output  logic               dram_write,
    output  logic   [63:0]      dram_wdata,
    input   logic               dram_ready,

    input   logic   [31:0]      dram_raddr,
    input   logic   [63:0]      dram_rdata,
    input   logic               dram_rvalid

);

logic        fifo_full;
logic        fifo_empty;
logic        fifo_wr_en;
logic        fifo_rd_en;
logic [31:0] fifo_pc;
logic [31:0] fifo_inst;
logic [105:0] fifo_rd_data;

logic [31:0] i_ufp_addr;
logic [3:0]  i_ufp_rmask;
logic [3:0]  i_ufp_wmask;
logic [31:0] i_ufp_rdata;
logic [31:0] i_ufp_wdata;
logic        i_ufp_resp;
logic        i_ufp_accept;

logic [255:0] i_dfp_rdata;
logic         i_dfp_resp;
logic [31:0]  i_dfp_addr;
logic         i_dfp_read;
logic         i_dfp_write;
logic [1:0]   burst_count;

//RAS signals
logic decode_is_call;
logic decode_is_return;
logic [31:0] ras_top;
ras_ptr_t    ras_ptr;

logic dispatch;
logic decode_valid;
decode_reg_t decode_reg;

//ROB signals
logic rob_allocate;
rob_dispatch_information_t rob_allocate_info;
rob_index_t rob_allocated_idx;
logic rob_full;
rob_entry_t rob_commit_info;
logic rob_commit;
common_data_bus_t cdb;

//PRF signals
phys_reg_index_t prf_prs1;
phys_reg_index_t prf_prs2;
logic prf_allocate;
phys_reg_index_t prf_allocate_idx;
phys_reg_entry_t prf_src1;
phys_reg_entry_t prf_src2;

//rename signals
renamed_inst_t renamed_packet;

//alu rename
renamed_inst_t alu_rs_packet;
logic alu_rs_full;
logic alu_rs_push;
logic alu_issue_valid;
logic alu_issue_ready;

//branch rename
logic branch_rs_full;
logic branch_rs_push;
logic branch_issue_valid;
logic branch_issue_ready;
logic branch_in_ready;
renamed_inst_t branch_rs_packet;
common_data_bus_t branch_cdb;
logic branch_sel;
logic actual_taken;
logic [31:0] actual_next_pc;

//memory rename
renamed_inst_t mem_rs_packet;
logic mem_rs_full;
logic mem_rs_push;
logic mem_issue_valid;
logic mem_issue_ready;
logic lsq_full;
lsq_index_t lsq_alloc_idx;

//MUL/DIV rename
renamed_inst_t md_rs_packet, issue_packet;
phys_reg_entry_t exec_src1, exec_src2;
logic md_rs_full, md_rs_push;
logic md_issue_valid, md_issue_ready;
logic alu_in_ready, md_in_ready;
common_data_bus_t alu_cdb, md_cdb;
logic alu_sel, md_sel;

// assign dram_write = 1'b0;
// assign dram_wdata = '0;
assign decode_valid = !fifo_empty;

localparam fetch_fifo_depth = 16; //fetch needs to know the depth of the fifo so it can stall if necessary
logic [$clog2(fetch_fifo_depth + 1) - 1:0] occupancy;

//gshare signals
logic branch_prediction;
logic [9:0] chosen_pht_index; //outputs current pred and pht idx

logic [9:0] update_pht_index; //inputs to update pht
logic branch_result;
logic update_valid;

logic btb_hit;
logic [31:0] btb_target;
logic        btb_update_valid;
logic [31:0] btb_update_pc;
logic [31:0] btb_update_target;
logic btb_unconditional;
logic update_unconditional;

logic [9:0]  fifo_pht_index;
logic [31:0] fifo_predicted_next_pc;

logic flush;
logic [31:0] redirect_pc;
logic commit_is_branch;

logic decode_redirect;
logic frontend_redirect;
logic [31:0] frontend_redirect_pc;
//early flush signals
// assign decode_redirect = dispatch && (decode_fixed.predicted_next_pc != decode_reg.predicted_next_pc);
// assign frontend_redirect = flush || decode_redirect;
// assign frontend_redirect_pc = flush ? redirect_pc : decode_fixed.predicted_next_pc;

assign commit_is_branch =
    (rob_commit_info.dispatch_info.instr_type == BRANCH_T) ||
    (rob_commit_info.dispatch_info.instr_type == JAL_T) ||
    (rob_commit_info.dispatch_info.instr_type == JALR_T);
assign btb_update_valid = rob_commit && commit_is_branch && rob_commit_info.actual_taken;
assign btb_update_pc = rob_commit_info.dispatch_info.pc;
assign btb_update_target = rob_commit_info.actual_next_pc;
assign update_unconditional = (rob_commit_info.dispatch_info.instr_type == JAL_T) || (rob_commit_info.dispatch_info.instr_type == JALR_T);

assign flush = rob_commit && rob_commit_info.mispredict;
assign redirect_pc = rob_commit_info.actual_next_pc;

assign update_valid = rob_commit && (rob_commit_info.dispatch_info.instr_type == BRANCH_T);
assign update_pht_index = rob_commit_info.dispatch_info.pht_index;
assign branch_result = rob_commit_info.actual_taken;

assign decode_is_call = (decode_reg.instr_type == JALR_T || decode_reg.instr_type == JAL_T) && (decode_reg.rd_s == 5'd1 || decode_reg.rd_s == 5'd5);
assign decode_is_return = (decode_reg.instr_type == JALR_T) &&
                          (decode_reg.rs1_s == 5'd1 || decode_reg.rs1_s == 5'd5) &&
                          (decode_reg.rd_s != 5'd1 && decode_reg.rd_s != 5'd5);

//memory fu to lsq
logic mem_in_ready;
logic mem_out_valid, lsq_mem_ready;
lsq_index_t mem_lsq_idx;
logic [31:0] mem_addr, mem_data;
logic [3:0] mem_byte_mask;

//rob to lsq
logic rob_head_valid;
rob_index_t rob_head_idx;

//lsq to wb and rob
common_data_bus_t lsq_cdb;
logic lsq_sel;
logic [31:0] lsq_rvfi_addr;
logic [3:0] lsq_rvfi_rmask, lsq_rvfi_wmask;
logic [31:0] lsq_rvfi_rdata, lsq_rvfi_wdata;

//lsq to dcache
logic [31:0] d_ufp_addr, d_ufp_wdata, d_ufp_rdata;
logic [3:0] d_ufp_rmask, d_ufp_wmask;
logic d_ufp_resp, d_ufp_accept;

// dcache to mem arbiter
logic [31:0] d_dfp_addr;
logic d_dfp_read, d_dfp_write;
logic [255:0] d_dfp_wdata, d_dfp_rdata;
logic d_dfp_resp;

//adapter to dram wires
logic [31:0] adapter_addr;
logic adapter_read, adapter_write;
logic [255:0] adapter_wdata, adapter_rdata;
logic adapter_resp;

logic rob_cdb_mispredict;
logic store_done_valid;             // early store commit signals  
rob_index_t store_done_rob_idx;                
logic [31:0] store_done_addr, store_done_wdata; 
logic [3:0] store_done_wmask;                  

rob_dispatch_information_t rob_cdb_info;
logic early_redirect;
logic redirect_pending;
rob_index_t pending_rob_idx;

assign early_redirect = rob_cdb_mispredict && (!redirect_pending || (rob_index_t'(cdb.rob_idx - rob_head_idx) < rob_index_t'(pending_rob_idx - rob_head_idx)));

always_ff @(posedge clk) begin
    if (rst || flush) begin
        redirect_pending <= 1'b0;
        pending_rob_idx <= '0;
    end else if (early_redirect) begin
        redirect_pending <= 1'b1;
        pending_rob_idx <= cdb.rob_idx;
    end
end

rob_dispatch_information_t fix_info;
logic fix_taken;
assign fix_info = early_redirect ? rob_cdb_info : rob_commit_info.dispatch_info;
assign fix_taken = early_redirect ? cdb.actual_taken : rob_commit_info.actual_taken;

logic restore_push_t;
assign restore_push_t = ((fix_info.instr_type == JAL_T) || (fix_info.instr_type == JALR_T)) && (fix_info.arch_rd == 5'd1 || fix_info.arch_rd == 5'd5);


decode_reg_t decode_fixed;

always_comb begin
    decode_fixed = decode_reg;
    if (decode_is_return) begin
        decode_fixed.predicted_next_pc = ras_top;
    end
    if (decode_is_call) begin
        decode_fixed.ras_ptr = ras_ptr_t'(ras_ptr + 1'b1);
    end else if (decode_is_return) begin
        decode_fixed.ras_ptr = ras_ptr_t'(ras_ptr - 1'b1);
    end else begin
        decode_fixed.ras_ptr = ras_ptr;
    end
end

// prefetch, lsq, and cache connection

logic pf_update_valid;
logic [31:0] pf_update_pc;
logic [31:0] pf_update_addr;
logic stride_pf_valid;
logic [31:0] stride_pf_addr;
logic stride_pf_ready;

RAS ras_i(
    .clk(clk),
    .rst(rst),

    .push(dispatch && decode_is_call),
    .push_addr(decode_reg.pc + 32'd4),
    .pop(dispatch && decode_is_return),
    .stack_top(ras_top),
    .stack_ptr(ras_ptr),

    .restore(early_redirect || flush),
    .restore_ptr(fix_info.ras_ptr),
    .restore_push(restore_push_t),
    .restore_addr(fix_info.pc + 32'd4)

);

//front end redirect logic

logic commit_redirect;
assign commit_redirect = flush && !redirect_pending;
assign decode_redirect = dispatch && (decode_fixed.predicted_next_pc != decode_reg.predicted_next_pc);
assign frontend_redirect = early_redirect || commit_redirect || decode_redirect;
always_comb begin
    if (early_redirect) begin
        frontend_redirect_pc = cdb.actual_next_pc;
    end else if (commit_redirect) begin
        frontend_redirect_pc = redirect_pc;
    end else begin
        frontend_redirect_pc = decode_fixed.predicted_next_pc;
    end
end


gshare gshare(
    .clk(clk),
    .rst(rst),

    .pc(i_ufp_addr),

    .prediction(branch_prediction),
    .chosen_pht_index(chosen_pht_index),


    .update_pht_index(update_pht_index),
    .branch_result(branch_result),
    .update_valid(update_valid)
);

btb btb_i ( //direct mapped cache for now, can make this better later
    .clk(clk),
    .rst(rst),

    .pc(i_ufp_addr),
    .btb_hit(btb_hit),
    .btb_target(btb_target), //predicted pc
    .btb_unconditional(btb_unconditional),

    .update_valid(btb_update_valid),
    .update_pc(btb_update_pc), //pc of the branch
    .update_target(btb_update_target),//correct pc for branch
    .update_unconditional(update_unconditional)
);

fetch #(.depth(fetch_fifo_depth)) fetch_i(
    .clk(clk),
    .rst(rst),
    .flush(frontend_redirect),
    .redirect_pc(frontend_redirect_pc),
    .ufp_rdata(i_ufp_rdata),
    .ufp_resp(i_ufp_resp),
    .ufp_accept(i_ufp_accept),
    .ufp_addr(i_ufp_addr),
    .ufp_rmask(i_ufp_rmask),

    .fifo_full(fifo_full),
    .fifo_wr_en(fifo_wr_en),
    .fifo_pc(fifo_pc),
    .fifo_inst(fifo_inst),

    .occupancy(occupancy),
    .btb_hit(btb_hit),
    .btb_target(btb_target),
    .branch_prediction(branch_prediction),
    .chosen_pht_index(chosen_pht_index),
    .btb_unconditional(btb_unconditional),

    .fifo_pht_index(fifo_pht_index),
    .fifo_predicted_next_pc(fifo_predicted_next_pc)
);

fifo #(.depth(fetch_fifo_depth)) fifo_i(
    .clk(clk),
    .rst(rst),
    .flush(frontend_redirect),
    .wr_en(fifo_wr_en),
    .rd_en(dispatch),
    .write_data({fifo_pht_index, fifo_predicted_next_pc, fifo_pc, fifo_inst}), //need to keep track of pht index and predicted next_pc to validate later
    .read_data(fifo_rd_data),
    .full(fifo_full),
    .empty(fifo_empty),
    .occupancy(occupancy)
);


cacheline_adapter cacheline_adapter_i(
    .clk(clk),
    .rst(rst),
    .dfp_addr(adapter_addr),
    .dfp_read(adapter_read),
    .dfp_write(adapter_write),
    .dfp_wdata(adapter_wdata),
    .dfp_rdata(adapter_rdata),
    .dfp_resp(adapter_resp),
    .dram_addr(dram_addr),
    .dram_read(dram_read),
    .dram_write(dram_write),
    .dram_wdata(dram_wdata),
    .dram_ready(dram_ready),
    .dram_raddr(dram_raddr),
    .dram_rdata(dram_rdata),
    .dram_rvalid(dram_rvalid)
);

icache #(.PREFETCH(1), .BANKS(2)) icache_i(
    .clk(clk),
    .rst(rst),
    .ufp_addr(i_ufp_addr),
    .ufp_rmask(i_ufp_rmask),
    .ufp_wmask(4'b0000),
    .ufp_rdata(i_ufp_rdata),
    .ufp_wdata(32'b0),
    .ufp_resp(i_ufp_resp),
    .ufp_accept(i_ufp_accept),
    .dfp_addr(i_dfp_addr),
    .dfp_read(i_dfp_read),
    .dfp_write(),
    .dfp_rdata(i_dfp_rdata),
    .dfp_wdata(),
    .dfp_resp(i_dfp_resp),
    .pf_request_valid(1'b0), //next line prefetcher
    .pf_request_addr(32'b0),
    .pf_request_ready()
);

icache #(.PREFETCH(2)) dcache_i (
    .clk(clk),
    .rst(rst),
    .ufp_addr(d_ufp_addr),
    .ufp_rmask(d_ufp_rmask),
    .ufp_wmask(d_ufp_wmask),
    .ufp_wdata(d_ufp_wdata),
    .ufp_rdata(d_ufp_rdata),
    .ufp_resp(d_ufp_resp),
    .ufp_accept(d_ufp_accept),
    .dfp_addr(d_dfp_addr),
    .dfp_read(d_dfp_read),
    .dfp_write(d_dfp_write),
    .dfp_wdata(d_dfp_wdata),
    .dfp_rdata(d_dfp_rdata),
    .dfp_resp(d_dfp_resp),

    .pf_request_valid(stride_pf_valid),  
    .pf_request_addr(stride_pf_addr),    
    .pf_request_ready(stride_pf_ready)
);

stride_prefetch stride_prefetch_i (   
    .clk(clk),                        
    .rst(rst),                         
    .update_valid(pf_update_valid),    
    .update_pc(pf_update_pc),          
    .update_addr(pf_update_addr),      
    .prefetch_valid(stride_pf_valid),  
    .prefetch_addr(stride_pf_addr),    
    .prefetch_ready(stride_pf_ready)   
); 


decode decode_i(
    .pc(fifo_rd_data[63:32]),
    .instr(fifo_rd_data[31:0]),
    .pht_idx(fifo_rd_data[105:96]),
    .pred_pc(fifo_rd_data[95:64]),
    .decode_reg(decode_reg)
);


ROB rob(
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .allocate(rob_allocate),//instruction coming from dispatch
    .rob_info(rob_allocate_info), //input for allocate from renaming
    .allocate_rob_idx(rob_allocated_idx),//index where instr was allocated
    .full(rob_full),
    .commit_info(rob_commit_info),//ROB head entry (oldest instr)
    .commit(rob_commit),//oldest ROB entry done signal
    .cdb(cdb), //cdb from writeback
    .issue_fire((alu_issue_valid && alu_issue_ready) || (md_issue_valid  && md_issue_ready) || (branch_issue_valid && branch_issue_ready) || (mem_issue_valid && mem_issue_ready)),
    .issue_rob_idx(issue_packet.rob_idx),
    .issue_rs1_value(issue_packet.rs1_used ? exec_src1.data : 32'b0),
    .issue_rs2_value(issue_packet.rs2_used ? exec_src2.data : 32'b0),
    .rob_head_valid(rob_head_valid),
    .rob_head_idx(rob_head_idx),
    .memory_writeback(lsq_cdb.valid && lsq_sel),
    .memory_addr(lsq_rvfi_addr),
    .memory_rmask(lsq_rvfi_rmask),
    .memory_wmask(lsq_rvfi_wmask),
    .memory_rdata(lsq_rvfi_rdata),
    .memory_wdata(lsq_rvfi_wdata),
    .cdb_mispredict(rob_cdb_mispredict),
    .cdb_dispatch_info(rob_cdb_info), 
    .store_done_valid(store_done_valid),     //early store commit stuff
    .store_done_rob_idx(store_done_rob_idx), 
    .store_done_addr(store_done_addr),       
    .store_done_wmask(store_done_wmask),    
    .store_done_wdata(store_done_wdata)    
);

phys_reg_index_t committed_map[num_arch_reg];

RRAT rrat_i (
    .clk(clk),
    .rst(rst),
    .commit_we(rob_commit && rob_commit_info.dispatch_info.writes_rd),
    .arch_rd(rob_commit_info.dispatch_info.arch_rd),
    .phys_rd(rob_commit_info.dispatch_info.phys_rd),
    .committed_map(committed_map)
);

physical_reg_file prf(
    .clk(clk),
    .rst(rst),
    .prs1(prf_prs1), //phy reg index for src1
    .prs2(prf_prs2), //phy reg index for src2
    .allocate(prf_allocate),
    .alloc_idx(prf_allocate_idx), //index of phy rd reg to allocate from free list i think?
    .cdb(cdb),
    .src1(prf_src1), //output data value of that phy reg
    .src2(prf_src2),
    .exec_prs1(issue_packet.prs1),
    .exec_prs2(issue_packet.prs2),
    .exec_src1(exec_src1),
    .exec_src2(exec_src2)
);

logic commit_free_old_register;
phys_reg_index_t commit_old_phys_reg;

assign commit_free_old_register = rob_commit && rob_commit_info.dispatch_info.writes_rd; // free a register if the rob is commiting and that instruction that is commiting wrote back to a register
assign commit_old_phys_reg = rob_commit_info.dispatch_info.old_phys_rd;

renaming rename(
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .committed_reg_map(committed_map),
    .decode_info(decode_fixed),
    .decode_valid(decode_valid),
    .dispatch(dispatch),

    //ROB
    .rob_full(rob_full),
    .rob_alloc_idx(rob_allocated_idx),
    .rob_allocate(rob_allocate),
    .rob_info(rob_allocate_info),

    //IQ
    .alu_iq_full(alu_rs_full),
    .mul_iq_full(md_rs_full),
    .alu_iq_push(alu_rs_push),
    .mul_iq_push(md_rs_push),
    .branch_iq_full(branch_rs_full),
    .branch_iq_push(branch_rs_push),
    .mem_iq_full(mem_rs_full),
    .mem_iq_push(mem_rs_push),
    .renamed_inst(renamed_packet),

    //PRF
    .prs1(prf_prs1),
    .prs2(prf_prs2),
    .src1(prf_src1),
    .src2(prf_src2),
    .prf_allocate(prf_allocate),
    .prf_alloc_idx(prf_allocate_idx),

    //Commit
    .free_old_reg(commit_free_old_register),
    .old_phys_reg(commit_old_phys_reg),

    //LSQ
    .lsq_full(lsq_full),
    .lsq_alloc_idx(lsq_alloc_idx),

    .dispatch_stall(redirect_pending)
);
assign branch_issue_ready = branch_issue_valid && branch_in_ready;
assign md_issue_ready = !branch_issue_ready && md_issue_valid && md_in_ready;
assign mem_issue_ready = !branch_issue_ready && !md_issue_ready && mem_issue_valid && mem_in_ready;
assign alu_issue_ready = !branch_issue_ready && !md_issue_ready && !mem_issue_ready && alu_in_ready;

always_comb begin
    issue_packet = alu_rs_packet;
    if (branch_issue_ready) issue_packet = branch_rs_packet;
    else if (md_issue_ready) issue_packet = md_rs_packet;
    else if (mem_issue_ready) issue_packet = mem_rs_packet;
end

//alu res station
reservation_station #(
    .res_size(8)
) alu_rs (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .dispatch_valid(alu_rs_push),
    .res_station_entry(renamed_packet),
    .full(alu_rs_full),
    .res_station_output(alu_rs_packet),
    .cdb_in(cdb),
    .issue_valid(alu_issue_valid),
    .issue_ready(alu_issue_ready)
);

//md res station
reservation_station #(
    .res_size(8)
) md_rs (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .dispatch_valid(md_rs_push),
    .res_station_entry(renamed_packet),
    .full(md_rs_full),
    .res_station_output(md_rs_packet),
    .cdb_in(cdb),
    .issue_valid(md_issue_valid),
    .issue_ready(md_issue_ready)
);

//branch res station
reservation_station #(
    .res_size(8)
) branch_rs (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .dispatch_valid(branch_rs_push),
    .res_station_entry(renamed_packet),
    .full(branch_rs_full),
    .res_station_output(branch_rs_packet),
    .cdb_in(cdb),
    .issue_valid(branch_issue_valid),
    .issue_ready(branch_issue_ready)
);

//memory res station
reservation_station #(
    .res_size(8)
) mem_rs (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .dispatch_valid(mem_rs_push),
    .res_station_entry(renamed_packet),
    .full(mem_rs_full),
    .res_station_output(mem_rs_packet),
    .cdb_in(cdb),
    .issue_valid(mem_issue_valid),
    .issue_ready(mem_issue_ready)
);

//alu
alu alu_i (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .in_valid(alu_issue_valid && alu_issue_ready),

    .inst_in(alu_rs_packet),
    .rs1_v(exec_src1.data),
    .rs2_v(exec_src2.data),
    .cdb_out(alu_cdb),

    .in_ready(alu_in_ready),
    .out_ready(alu_sel)
);

//mult/div unit
mult_div_unit md_i (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .in_valid(md_issue_valid && md_issue_ready),
    .in_ready(md_in_ready),
    .inst_in(md_rs_packet),
    .rs1_v(exec_src1.data),
    .rs2_v(exec_src2.data),
    .cdb_out(md_cdb),
    .out_ready(md_sel)
);

branch branch_i (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .in_valid(branch_issue_valid && branch_issue_ready),
    .in_ready(branch_in_ready),
    .inst_in(branch_rs_packet),
    .rs1_v(exec_src1.data),
    .rs2_v(exec_src2.data),
    .actual_taken(actual_taken),
    .actual_next_pc(actual_next_pc),
    .cdb_out(branch_cdb),
    .out_ready(branch_sel)
);

memory memory_i (
    .in_valid(mem_issue_valid && mem_issue_ready),
    .in_ready(mem_in_ready),
    .inst_in(mem_rs_packet),
    .rs1_v(exec_src1.data),
    .rs2_v(exec_src2.data),
    .out_valid(mem_out_valid),
    .lsq_index(mem_lsq_idx),
    .out_addr(mem_addr),
    .out_data(mem_data),
    .out_byte_mask(mem_byte_mask)
);

lsq lsq_i (
    .clk(clk),
    .rst(rst),
    .flush(flush),
    .dispatch_valid(mem_rs_push),
    .full(lsq_full),
    .allocate_lsq_idx(lsq_alloc_idx),
    .dispatch_opcode(renamed_packet.opcode),
    .dispatch_rob_idx(renamed_packet.rob_idx),
    .dispatch_prd(renamed_packet.prd),
    .dispatch_writes_rd(renamed_packet.writes_rd),
    .mem_valid(mem_out_valid),
    .mem_is_store((mem_rs_packet.opcode == SB) || (mem_rs_packet.opcode == SW) || (mem_rs_packet.opcode == SH)),
    .mem_ready(lsq_mem_ready),
    .mem_lsq_idx(mem_lsq_idx),
    .mem_addr(mem_addr),
    .mem_data(mem_data),
    .mem_byte_mask(mem_byte_mask),
    .ufp_addr(d_ufp_addr),
    .ufp_rmask(d_ufp_rmask),
    .ufp_wmask(d_ufp_wmask),
    .ufp_wdata(d_ufp_wdata),
    .ufp_rdata(d_ufp_rdata),
    .ufp_resp(d_ufp_resp),
    .ufp_accept(d_ufp_accept),
    .cdb_out(lsq_cdb),
    .out_ready(lsq_sel),
    .rvfi_mem_addr(lsq_rvfi_addr),
    .rvfi_mem_rmask(lsq_rvfi_rmask),
    .rvfi_mem_wmask(lsq_rvfi_wmask),
    .rvfi_mem_rdata(lsq_rvfi_rdata),
    .rvfi_mem_wdata(lsq_rvfi_wdata), 
    .commit_store(rob_commit && (rob_commit_info.dispatch_info.instr_type == STORE_T)), 
    .store_done_valid(store_done_valid),     
    .store_done_rob_idx(store_done_rob_idx), 
    .store_done_addr(store_done_addr),      
    .store_done_wmask(store_done_wmask),   
    .store_done_wdata(store_done_wdata),
    .pf_update_valid(pf_update_valid),        
    .pf_update_pc(pf_update_pc),              
    .pf_update_addr(pf_update_addr),
    .dispatch_pc(decode_reg.pc)
);

//arbiter between alu and md
fu_arbiter wb_arbiter_i (
    .alu_cdb(alu_cdb),
    .md_cdb(md_cdb),
    .branch_cdb(branch_cdb),
    .lsq_cdb(lsq_cdb),
    .alu_sel(alu_sel),
    .md_sel(md_sel),
    .branch_sel(branch_sel),
    .lsq_sel(lsq_sel),
    .cdb(cdb)
);

mem_arbiter mem_arbiter_i (
    .clk(clk),
    .rst(rst),
    .icache_addr(i_dfp_addr),
    .icache_read(i_dfp_read),
    .icache_rdata(i_dfp_rdata),
    .icache_resp(i_dfp_resp),
    .dcache_addr(d_dfp_addr),
    .dcache_read(d_dfp_read),
    .dcache_write(d_dfp_write),
    .dcache_wdata(d_dfp_wdata),
    .dcache_rdata(d_dfp_rdata),
    .dcache_resp(d_dfp_resp),
    .adapter_addr(adapter_addr),
    .adapter_read(adapter_read),
    .adapter_write(adapter_write),
    .adapter_wdata(adapter_wdata),
    .adapter_rdata(adapter_rdata),
    .adapter_resp(adapter_resp)
);

//spike signal monitors
        logic           monitor_valid;
        logic   [63:0]  monitor_order;
        logic   [31:0]  monitor_inst;
        logic   [4:0]   monitor_rs1_addr;
        logic   [4:0]   monitor_rs2_addr;
        logic   [31:0]  monitor_rs1_rdata;
        logic   [31:0]  monitor_rs2_rdata;
        logic           monitor_regf_we;
        logic   [4:0]   monitor_rd_addr;
        logic   [31:0]  monitor_rd_wdata;
        logic   [31:0]  monitor_pc_rdata;
        logic   [31:0]  monitor_pc_wdata;
        logic   [31:0]  monitor_mem_addr;
        logic   [3:0]   monitor_mem_rmask;
        logic   [3:0]   monitor_mem_wmask;
        logic   [31:0]  monitor_mem_rdata;
        logic   [31:0]  monitor_mem_wdata;

assign monitor_valid     = rob_commit;
// assign monitor_order     = '0;
assign monitor_inst      = rob_commit_info.dispatch_info.instr;
assign monitor_rs1_addr  = rob_commit_info.dispatch_info.arch_rs1;
assign monitor_rs2_addr  = rob_commit_info.dispatch_info.arch_rs2;
assign monitor_rs1_rdata = rob_commit_info.rs1_value;
assign monitor_rs2_rdata = rob_commit_info.rs2_value;
assign monitor_rd_addr   = rob_commit_info.dispatch_info.writes_rd ? rob_commit_info.dispatch_info.arch_rd : 5'd0;
assign monitor_rd_wdata  = rob_commit_info.dispatch_info.writes_rd ? rob_commit_info.rd_value : 32'd0;
assign monitor_pc_rdata  = rob_commit_info.dispatch_info.pc;
assign monitor_pc_wdata = commit_is_branch ? rob_commit_info.actual_next_pc : rob_commit_info.dispatch_info.pc + 32'd4;
assign monitor_regf_we   = rob_commit_info.dispatch_info.writes_rd;
assign monitor_mem_addr  = rob_commit_info.mem_addr;
assign monitor_mem_rmask = rob_commit_info.mem_rmask;
assign monitor_mem_wmask = rob_commit_info.mem_wmask;
assign monitor_mem_rdata = rob_commit_info.mem_rdata;
assign monitor_mem_wdata = rob_commit_info.mem_wdata;

always_ff @(posedge clk) begin
    if (rst) begin
        monitor_order <= '0;
    end
    else if (rob_commit) begin
        monitor_order <= monitor_order + 64'd1;
    end
end
endmodule : cpu
