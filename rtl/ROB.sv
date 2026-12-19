module ROB
import rv32im_types::*;
(
    input logic         clk,
    input logic         rst,
    input logic         flush,

    input logic         allocate,               // says that an instruction is coming from dispatch
    input rob_dispatch_information_t   rob_info, // gonna make a type for this

    output rob_index_t  allocate_rob_idx, //given back to the instruction so it knows where in the ROB it is
    output logic        full,

    output rob_entry_t  commit_info,
    output logic        commit,

    input common_data_bus_t cdb, //cbd says when an instruction can retire

    input logic        issue_fire, //instruction was accepted by an FU
    input rob_index_t  issue_rob_idx,
    input logic [31:0] issue_rs1_value,
    input logic [31:0] issue_rs2_value,

    //connection to lsq
    output logic       rob_head_valid,
    output rob_index_t rob_head_idx,

    input logic        memory_writeback,
    input logic [31:0] memory_addr,
    input logic [3:0]  memory_rmask,
    input logic [3:0]  memory_wmask,
    input logic [31:0] memory_rdata,
    input logic [31:0] memory_wdata,

    output logic cdb_mispredict,
    output rob_dispatch_information_t cdb_dispatch_info, 

    input logic   store_done_valid,    //early store commit signals
    input rob_index_t  store_done_rob_idx, 
    input logic [31:0] store_done_addr,    
    input logic [3:0]  store_done_wmask,   
    input logic [31:0] store_done_wdata    
);

    rob_entry_t slots[rob_size]; //creates an array of the size of the rob all

    logic [rob_index:0] tail; //these pointers are an extra bit wide to wrap
    logic [rob_index:0] head; //used to check full/empty

    rob_index_t head_idx, tail_idx; //just the lower bits of head/tail to idx the array

    assign head_idx = head[rob_index - 1:0]; //lower bits
    assign tail_idx = tail[rob_index - 1:0]; //lower bits

    logic empty;

    assign empty = (head == tail);
    assign full = (head_idx == tail_idx) && (head[rob_index] != tail[rob_index]); // lower bits are the same but upper bit is not meaning it wrapped

    assign allocate_rob_idx = tail_idx;
    assign commit_info = slots[head_idx];

    logic do_allocate; //when are we actually allowing an entry to enter
    assign do_allocate = allocate && !full;  //an instruction is coming in and the ROB isn't full so we can give the instruction and rob index

    assign commit = !rst && !empty && slots[head_idx].valid && slots[head_idx].done; //constantly checking if the head is done so it can be commited

    assign rob_head_valid = !rst && !empty && slots[head_idx].valid;
    assign rob_head_idx = head_idx;

    assign cdb_dispatch_info = slots[cdb.rob_idx].dispatch_info;
    assign cdb_mispredict = !rst && !flush && cdb.valid && cdb.is_branch && slots[cdb.rob_idx].valid &&
                            (cdb.actual_next_pc != slots[cdb.rob_idx].dispatch_info.predicted_next_pc);

    always_ff @(posedge clk) begin
        if (rst) begin
            head <= '0; //
            tail <= '0;
            for (integer i = 0; i < rob_size; i++) begin
                slots[i] <= '0;
            end
        end else if (flush) begin
            head <= tail; //empties the fifo
            for (integer i = 0; i < rob_size; i++) begin
                slots[i].valid <= 1'b0;
            end
        end else begin
            if (do_allocate) begin
                slots[tail_idx].dispatch_info <= rob_info;
                slots[tail_idx].valid <= 1'b1;
                slots[tail_idx].done <= 1'b0;
                slots[tail_idx].mispredict <= 1'b0;
                slots[tail_idx].branch_pred <= 1'b0;   ///// NEED TO BE CHANGED FOR CP3 ////
                slots[tail_idx].branch_target <= '0;

                slots[tail_idx].mem_addr <= '0;
                slots[tail_idx].mem_rmask <= '0;
                slots[tail_idx].mem_wmask <= '0;
                slots[tail_idx].mem_rdata <= '0;
                slots[tail_idx].mem_wdata <= '0;

                tail <= tail + 1'b1;
            end
            if (cdb.valid && slots[cdb.rob_idx].valid) begin
                slots[cdb.rob_idx].done <= 1'b1;
                slots[cdb.rob_idx].rd_value <= cdb.writes_rd ? cdb.data : 32'b0;
                if (cdb.is_branch) begin
                    slots[cdb.rob_idx].mispredict <= cdb.actual_next_pc != slots[cdb.rob_idx].dispatch_info.predicted_next_pc;
                    slots[cdb.rob_idx].actual_taken <= cdb.actual_taken;
                    slots[cdb.rob_idx].actual_next_pc <= cdb.actual_next_pc;
                end

                if (memory_writeback) begin
                    slots[cdb.rob_idx].mem_addr <= memory_addr;
                    slots[cdb.rob_idx].mem_rmask <= memory_rmask;
                    slots[cdb.rob_idx].mem_wmask <= memory_wmask;
                    slots[cdb.rob_idx].mem_rdata <= memory_rdata;
                    slots[cdb.rob_idx].mem_wdata <= memory_wdata;
                end
            end
            if (store_done_valid && slots[store_done_rob_idx].valid) begin // early store commit info
                slots[store_done_rob_idx].done <= 1'b1;                     
                slots[store_done_rob_idx].rd_value <= '0;                
                slots[store_done_rob_idx].mem_addr <= store_done_addr;    
                slots[store_done_rob_idx].mem_rmask <= '0;                 
                slots[store_done_rob_idx].mem_wmask <= store_done_wmask;   
                slots[store_done_rob_idx].mem_rdata <= '0;                
                slots[store_done_rob_idx].mem_wdata <= store_done_wdata;  
            end // ADDED
            if (commit) begin
                slots[head_idx].valid <= 1'b0; //that entry is no longer valid
                head <= head + 1'b1;
            end
            if (issue_fire) begin //only record values when a FU accepts the instruction
                slots[issue_rob_idx].rs1_value <= issue_rs1_value;
                slots[issue_rob_idx].rs2_value <= issue_rs2_value;
            end
        end
    end

endmodule
