module lsq
import rv32im_types::*;
(
    input logic clk,
    input logic rst,
    input logic flush,

    input logic dispatch_valid,
    output logic full,
    output lsq_index_t allocate_lsq_idx,
    input decode_opcode_t dispatch_opcode,
    input rob_index_t dispatch_rob_idx,
    input phys_reg_index_t dispatch_prd,
    input logic dispatch_writes_rd,

    input  logic mem_valid,
    input  logic mem_is_store,
    output logic mem_ready,
    input lsq_index_t mem_lsq_idx,
    input logic [31:0] mem_addr,
    input logic [31:0] mem_data,
    input logic [3:0] mem_byte_mask,

    output logic [31:0] ufp_addr,
    output logic [3:0] ufp_rmask,
    output logic [3:0] ufp_wmask,
    output logic [31:0] ufp_wdata,
    input logic [31:0] ufp_rdata,
    input logic ufp_resp,
    input logic ufp_accept,

    output common_data_bus_t cdb_out,
    input logic out_ready,

    //rvfi monitor signals
    output logic [31:0] rvfi_mem_addr,
    output logic [3:0] rvfi_mem_rmask,
    output logic [3:0] rvfi_mem_wmask,
    output logic [31:0] rvfi_mem_rdata,
    output logic [31:0] rvfi_mem_wdata,

    input  logic commit_store, //early commit signals
    output logic store_done_valid,
    output rob_index_t  store_done_rob_idx,
    output logic [31:0] store_done_addr,
    output logic [3:0]  store_done_wmask,
    output logic [31:0] store_done_wdata,

    //stride prefetcher signals
    input  logic [31:0] dispatch_pc,
    output logic        pf_update_valid,
    output logic [31:0] pf_update_pc,
    output logic [31:0] pf_update_addr
);

lsq_entry_t load_slots[lsq_size];
logic load_issued[lsq_size];
logic load_done[lsq_size];
logic [31:0] load_rdata[lsq_size];
logic [lsq_size-1:0] load_store_blocked;
logic [lsq_index:0] older_store_count[lsq_size];

lsq_entry_t store_slots[lsq_size];

logic [lsq_index:0] load_head, load_tail;
logic [lsq_index:0] store_head, store_tail;

lsq_index_t load_head_idx, load_tail_idx;
lsq_index_t store_head_idx, store_tail_idx;

assign load_head_idx = load_head[lsq_index-1:0];
assign load_tail_idx = load_tail[lsq_index-1:0];

assign store_head_idx = store_head[lsq_index-1:0];
assign store_tail_idx = store_tail[lsq_index-1:0];

//keep track of which stores are older than each load (load instructions must wait for preceding stores)
logic [lsq_index:0] older_store_tail[lsq_size]; 

logic load_empty, load_full;
logic store_empty, store_full;

//if head and tail are there same, it's empty
assign load_empty = (load_head == load_tail);
assign store_empty = (store_head == store_tail);

//if indices are equal but wrap bit isn't equal
assign load_full = (load_head_idx == load_tail_idx) && (load_head[lsq_index] != load_tail[lsq_index]);
assign store_full = (store_head_idx == store_tail_idx) && (store_head[lsq_index] != store_tail[lsq_index]);

//use dispatch opcode to decide upcoming signals
logic dispatch_is_store;
assign dispatch_is_store = (dispatch_opcode == SB) || (dispatch_opcode == SH) || (dispatch_opcode == SW);

assign full = store_full || load_full; //output full flag depending on dispatch opcode

assign allocate_lsq_idx = dispatch_is_store ? store_tail_idx : load_tail_idx; //update allocate index in both load and store q

logic do_allocate; //allocate a new lsq slot
assign do_allocate = dispatch_valid && !full && !flush;

logic [31:0] load_pc_array[lsq_size];

logic out_valid_q; //load result register in front of the cdb
lsq_index_t out_idx_q;
common_data_bus_t out_cdb_q;
logic [31:0] out_rvfi_addr_q;
logic [31:0] out_rvfi_rdata_q;
logic [3:0] out_rvfi_rmask_q;

logic inflight_valid; //one access in the dcache at a time
lsq_index_t inflight_idx;
logic inflight_is_store;
lsq_entry_t inflight_entry;
logic draining_load;

logic resp_now, resp_load_now, store_written;
assign resp_now = inflight_valid && ufp_resp; //a committed store survives a flush
assign resp_load_now = resp_now && !inflight_is_store && !draining_load && !flush; //only a live load response can produce a result
assign store_written = resp_now && inflight_is_store; //accepted stores are committed and must finish across a flush

logic do_complete; //writeback accepts lsq output packet
assign do_complete = cdb_out.valid && out_ready;

always_comb begin
    mem_ready = 1'b0;

    if (!flush) begin
        mem_ready = mem_is_store ? store_slots[mem_lsq_idx].valid && !store_slots[mem_lsq_idx].addr_ready 
        : load_slots[mem_lsq_idx].valid && !load_slots[mem_lsq_idx].addr_ready;
    end
end

logic do_update; //fills allocated slot with address, mask, and store data
assign do_update = mem_valid && mem_ready;

logic done_valid;
lsq_index_t done_idx;
lsq_index_t done_scan_idx;

always_comb begin
    done_valid = 1'b0;
    done_idx = '0;
    done_scan_idx = '0;

    //search for oldest completed load
    for (integer i = lsq_size-1; i >= 0; i--) begin
        done_scan_idx = lsq_index_t'(load_head_idx + lsq_index_t'(i));

        if (load_slots[done_scan_idx].valid && load_done[done_scan_idx] && !(out_valid_q && out_idx_q == done_scan_idx)) begin
            done_valid = 1'b1;
            done_idx = done_scan_idx;
        end
    end
end

logic out_load;
assign out_load = !flush && (!out_valid_q || do_complete) && (done_valid || resp_load_now);

//a store has its address and data so the rob can mark it done
assign store_done_valid = do_update && mem_is_store;
assign store_done_rob_idx = store_slots[mem_lsq_idx].rob_idx;
assign store_done_addr = {mem_addr[31:2], 2'b00};
assign store_done_wmask = mem_byte_mask;
assign store_done_wdata = mem_data;

logic [lsq_index:0] commit_cnt; //committed stores not yet written to the dcache

lsq_index_t next_idx;
assign next_idx = done_valid ? done_idx : inflight_idx;

logic [31:0] next_word;
assign next_word = done_valid ? load_rdata[done_idx] : ufp_rdata;

lsq_entry_t next_entry;
assign next_entry = done_valid ? load_slots[done_idx] : inflight_entry;

logic load_can_request;
logic store_can_request;
logic req_is_store;
lsq_entry_t req_entry;

logic [lsq_size-1:0] load_eligible;
lsq_index_t load_req_idx;
lsq_index_t load_scan_idx;

logic req_valid;
lsq_index_t req_idx;
logic request_fire; //dcache accepts lsq request

//choose which queue head will be presented to cache
always_comb begin
    req_valid = 1'b0;
    req_is_store = 1'b0;
    req_idx = '0;
    req_entry = '0;

    if (!flush && !inflight_valid) begin
        if (store_can_request) begin
            req_valid = 1'b1;
            req_is_store = 1'b1;
            req_idx = store_head_idx;
            req_entry = store_slots[store_head_idx];
        end
        else if (load_can_request) begin
            req_valid = 1'b1;
            req_idx = load_req_idx;
            req_entry = load_slots[load_req_idx];
        end
    end
end

//turn lsq entry into cache request
always_comb begin
    ufp_addr = '0;
    ufp_rmask = '0;
    ufp_wmask = '0;
    ufp_wdata = '0;

    if (req_valid) begin
        ufp_addr = {req_entry.addr[31:2], 2'b00};

        if (req_is_store) begin
            ufp_wmask = req_entry.byte_mask;
            ufp_wdata = req_entry.store_data;
        end
        else begin
            ufp_rmask = req_entry.byte_mask;
        end
    end
end

assign request_fire = req_valid && ufp_accept;

always_comb begin
    for (integer i = 0; i < lsq_size; i++) begin
        load_eligible[i] = load_slots[i].valid && load_slots[i].addr_ready && !load_issued[i] && !load_done[i] && !load_store_blocked[i];
    end
end

assign store_can_request = !store_empty && store_slots[store_head_idx].valid && store_slots[store_head_idx].addr_ready && (commit_cnt != '0);

always_comb begin
    load_can_request = 1'b0;
    load_req_idx = '0;
    load_scan_idx = '0;

    for (integer i = lsq_size-1; i >= 0; i--) begin
        load_scan_idx = lsq_index_t'(load_head_idx + lsq_index_t'(i));

        if (load_eligible[load_scan_idx]) begin
            load_can_request = 1'b1;
            load_req_idx = load_scan_idx;
        end
    end
end

logic [lsq_size-1:0] keep_store;
lsq_index_t store_age[lsq_size];

always_comb begin
    for (integer i = 0; i < lsq_size; i++) begin
        store_age[i] = lsq_index_t'(i) - store_head_idx; //age = store slot's distance from store head
        keep_store[i] = store_slots[i].valid && ({1'b0, store_age[i]} < commit_cnt); //extend store_age to match commit_cnt bit width
    end
end

always_comb begin
    for (integer i = 0; i < lsq_size; i++) begin
        older_store_count[i] = older_store_tail[i] - store_head; //determine how many older stores remain
        load_store_blocked[i] = 1'b0;

        for (integer j = 0; j < lsq_size; j++) begin
            if (store_slots[j].valid && ({1'b0, store_age[j]} < older_store_count[i])) begin //consider only valid and older stores
                if (!store_slots[j].addr_ready) begin //block store if store address is unknown
                    load_store_blocked[i] = 1'b1;
                end
                //else, block  if the store and load accesses overlap and they have the same byte allignment
                else if ((store_slots[j].addr[31:2] == load_slots[i].addr[31:2]) && (|(store_slots[j].byte_mask & load_slots[i].byte_mask))) begin
                    load_store_blocked[i] = 1'b1;
                end
            end
        end
    end
end 

logic [31:0] load_result;
logic [31:0] shifted_rdata;
assign shifted_rdata = next_word >> {next_entry.addr[1:0], 3'b000};

//load result formatting
always_comb begin
    unique case (next_entry.opcode)
        LB: load_result = {{24{shifted_rdata[7]}}, shifted_rdata[7:0]}; //sign extend (avoid synth warning)
        LBU: load_result = {24'b0, shifted_rdata[7:0]}; //width matching (avoid lint warning)
        LH: load_result = {{16{shifted_rdata[15]}}, shifted_rdata[15:0]}; //sign extend (avoid synth warning)
        LHU: load_result = {16'b0, shifted_rdata[15:0]}; //width matching (avoid lint warning)
        LW: load_result = next_word;
        default: load_result = '0;
    endcase
end

always_ff @(posedge clk) begin
    if (rst || flush) begin
        out_valid_q <= 1'b0;
        out_idx_q <= '0;
        out_cdb_q <= '0;
        out_rvfi_addr_q <= '0;
        out_rvfi_rmask_q <= '0;
        out_rvfi_rdata_q <= '0;
    end
    else if (out_load) begin
        out_valid_q <= 1'b1;
        out_idx_q <= next_idx;

        out_cdb_q <= '0;
        out_cdb_q.valid <= 1'b1;
        out_cdb_q.rob_idx <= next_entry.rob_idx;
        out_cdb_q.phys_reg <= next_entry.prd;
        out_cdb_q.writes_rd <= next_entry.writes_rd;
        out_cdb_q.data <= load_result;

        out_rvfi_addr_q <= {next_entry.addr[31:2], 2'b00};
        out_rvfi_rmask_q <= next_entry.byte_mask;
        out_rvfi_rdata_q <= next_word;
    end
    else if (do_complete) begin
        out_valid_q <= 1'b0;
    end
end

//assign cdb values and rvfi monitor signals
always_comb begin
    cdb_out = '0;
    rvfi_mem_addr = '0;
    rvfi_mem_rmask = '0;
    rvfi_mem_wmask = '0;
    rvfi_mem_rdata = '0;
    rvfi_mem_wdata = '0;

    //put lsq entry into the cdb
    if (out_valid_q) begin
        cdb_out = out_cdb_q;
        rvfi_mem_addr  = out_rvfi_addr_q;
        rvfi_mem_rmask = out_rvfi_rmask_q;
        rvfi_mem_rdata = out_rvfi_rdata_q;
    end
end

//queue management sequential block
always_ff @(posedge clk) begin
    if (rst) begin
        load_head <= '0;
        load_tail <= '0;
        store_head <= '0;
        store_tail <= '0;
        commit_cnt <= '0;

        for (integer i = 0; i < lsq_size; i++) begin
            load_slots[i].valid <= 1'b0;
            load_slots[i].addr_ready <= 1'b0;
            load_issued[i] <= 1'b0;
            load_done[i] <= 1'b0;

            store_slots[i].valid <= 1'b0;
            store_slots[i].addr_ready <= 1'b0;

            older_store_tail[i] <= '0;
        end
    end
    else if (flush) begin
        load_head <= '0;
        load_tail <= '0;

        for (integer i = 0; i < lsq_size; i++) begin
            load_slots[i].valid <= 1'b0;
            load_slots[i].addr_ready <= 1'b0;

            load_issued[i] <= 1'b0;
            load_done[i] <= 1'b0;

            if (!keep_store[i]) begin
                store_slots[i].valid <= 1'b0;
                store_slots[i].addr_ready <= 1'b0;
            end
        end

        store_tail <= store_head + commit_cnt;

        commit_cnt <= commit_cnt - (store_written ? 1'b1 : 1'b0);

        if (store_written) begin
            store_slots[store_head_idx].valid <= 1'b0;
            store_head <= store_head + 1'b1;
        end
    end
    else begin
        commit_cnt <= commit_cnt + (commit_store ? 1'b1 : 1'b0) - (store_written ? 1'b1 : 1'b0);

        //load request accept by cache
        if (request_fire && !req_is_store) begin
            load_issued[req_idx] <= 1'b1;
        end

        //save a live load's response into its own q entry
        if (resp_load_now) begin
            load_issued[inflight_idx] <= 1'b0;
            load_done[inflight_idx] <= 1'b1;
            load_rdata[inflight_idx] <= ufp_rdata;
        end

        if (do_allocate) begin //reserve new lq or sq slot and add it's metadata
            if (dispatch_is_store) begin //store allocation
                store_slots[store_tail_idx] <= '0;

                store_slots[store_tail_idx].valid <= 1'b1;
                store_slots[store_tail_idx].opcode <= dispatch_opcode;
                store_slots[store_tail_idx].rob_idx <= dispatch_rob_idx;
                store_slots[store_tail_idx].prd <= dispatch_prd;
                store_slots[store_tail_idx].writes_rd <= dispatch_writes_rd;

                store_tail <= store_tail + 1'b1;
            end
            else begin //load allocation
                load_slots[load_tail_idx] <= '0;

                load_slots[load_tail_idx].valid <= 1'b1;
                load_slots[load_tail_idx].opcode <= dispatch_opcode;
                load_slots[load_tail_idx].rob_idx <= dispatch_rob_idx;
                load_slots[load_tail_idx].prd <= dispatch_prd;
                load_slots[load_tail_idx].writes_rd <= dispatch_writes_rd;

                load_issued[load_tail_idx] <= 1'b0;
                load_done[load_tail_idx] <= 1'b0;

                older_store_tail[load_tail_idx] <= store_tail; 
                load_tail <= load_tail + 1'b1;

                load_pc_array[load_tail_idx] <= dispatch_pc;
            end
        end

        if (do_update) begin //update info for an existing lq or sq slot
            if (mem_is_store) begin
                store_slots[mem_lsq_idx].addr <= mem_addr;
                store_slots[mem_lsq_idx].store_data <= mem_data;
                store_slots[mem_lsq_idx].byte_mask <= mem_byte_mask;
                store_slots[mem_lsq_idx].addr_ready <= 1'b1;
            end
            else begin
                load_slots[mem_lsq_idx].addr <= mem_addr;
                load_slots[mem_lsq_idx].byte_mask <= mem_byte_mask;
                load_slots[mem_lsq_idx].addr_ready <= 1'b1;
            end
        end

        if (do_complete) begin
            load_slots[out_idx_q].valid <= 1'b0;
            load_issued[out_idx_q] <= 1'b0;
            load_done[out_idx_q] <= 1'b0;
        end

        if (store_written) begin
            store_slots[store_head_idx].valid <= 1'b0;
            store_head <= store_head + 1'b1;
        end

        if (!load_empty && (!load_slots[load_head_idx].valid || (do_complete && (out_idx_q == load_head_idx)))) begin
            load_head <= load_head + 1'b1;
        end
    end
end

//request tracking sequential block
always_ff @(posedge clk) begin
    if (rst) begin
        inflight_valid <= 1'b0;
        inflight_idx <= '0;
        inflight_is_store <= 1'b0;
        inflight_entry <= '0;
        draining_load <= 1'b0;
    end
    else if (flush) begin
        if (resp_now) begin
            inflight_valid <= 1'b0;
            draining_load <= 1'b0;
        end
        else if (inflight_valid && !inflight_is_store) begin
            draining_load <= 1'b1;
        end
    end
    else if (resp_now) begin
        inflight_valid <= 1'b0;
        draining_load <= 1'b0;
    end
    else if (request_fire) begin
        inflight_valid <= 1'b1;
        inflight_idx <= req_idx;
        inflight_is_store <= req_is_store;
        inflight_entry <= req_entry;
        draining_load <= 1'b0;
    end
end

//pf needs 1 cycle delay
always_ff @(posedge clk) begin
    if (rst || flush) begin
        pf_update_valid <= 1'b0;
        pf_update_pc <= '0;
        pf_update_addr <= '0;
    end
    else begin
        pf_update_valid <= request_fire && !req_is_store;

        if (request_fire && !req_is_store) begin
            pf_update_pc <= load_pc_array[req_idx];
            pf_update_addr <= {req_entry.addr[31:2], 2'b00};
        end
    end
end

endmodule
