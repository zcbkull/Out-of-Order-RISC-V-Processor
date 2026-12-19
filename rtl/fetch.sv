module fetch #(
    parameter   depth = 16
    // parameter   width = 64
)
(
    input   logic clk,
    input   logic rst,
    input   logic flush,
    input   logic [31:0] redirect_pc,
    input   logic [31:0]        ufp_rdata, //ufp=icache
    input   logic               ufp_resp,
    input   logic               ufp_accept,
    output  logic [31:0]        ufp_addr,
    output  logic [3:0]         ufp_rmask,

    input logic        branch_prediction,
    input logic [9:0]  chosen_pht_index,
    input logic        btb_hit,
    input logic [31:0] btb_target,
    input logic btb_unconditional,

    input   logic               fifo_full,
    output  logic               fifo_wr_en,
    output  logic [31:0]        fifo_pc,
    output  logic [31:0]        fifo_inst,

    output logic [9:0]  fifo_pht_index,
    output logic [31:0] fifo_predicted_next_pc,
    
    input logic [$clog2(depth + 1) - 1:0] occupancy
);

logic   [31:0]  pc, pc_next;
logic           icache_req; //need icache implemented
logic draining; //to ignore icache reqs sent before flush
// logic   [4:0]   fifo_count;

// Need these signals to prevent a situation where the fifo becomes full but there is an extra signal in the pipelined cache

logic [1:0] requests_coming; //there could be requests that are coming from the cache bc it is pipelined 
//at most 2

localparam count_width = $clog2(depth + 1) + 1; //one more because the depth 
localparam logic [count_width - 1:0] fifo_slots = depth; //
logic [count_width - 1:0] slots_reserved; //the amount of slots that are full are will be full

assign slots_reserved = count_width'(occupancy) + count_width'(requests_coming); 

assign pc_next = (btb_hit && (btb_unconditional || branch_prediction)) ? btb_target : pc + 32'd4;
assign icache_req = (slots_reserved < fifo_slots) && !rst && !flush && !draining;

assign ufp_addr = pc; //icache input address
assign ufp_rmask = (icache_req) ? 4'b1111 : 4'b0000; //read from icache if valid req

assign fifo_inst = ufp_rdata; //returned icache instruction -> fifo
assign fifo_wr_en = ufp_resp && !fifo_full && !rst && !flush && !draining;

always_ff @(posedge clk) begin
    if (rst) begin
        pc <= 32'hAAAAA000;
        fifo_pc <= 32'b0;
        // fifo_count <= '0;
        requests_coming <= 2'b00;
        fifo_pht_index <= '0;
        fifo_predicted_next_pc <= '0;
        draining <= 1'b0;
    end
    else begin
        if (flush) begin
            pc <= redirect_pc;
            draining <= (requests_coming > (ufp_resp ? 2'd1 : 2'd0));
        end else if (draining) begin
                if (ufp_resp && requests_coming == 2'd1)
                    draining <= 1'b0;
        end else if (ufp_accept) begin
            pc <= pc_next;
            fifo_pc <= pc;
            fifo_pht_index <= chosen_pht_index;
            fifo_predicted_next_pc <= pc_next;
        end
        
        if (ufp_accept && !ufp_resp) begin
            requests_coming <= requests_coming + 1'b1;
        end if (!ufp_accept && ufp_resp) begin
            requests_coming <= requests_coming - 1'b1;
        end
    end
end
endmodule