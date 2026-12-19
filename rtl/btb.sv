module btb 
import rv32im_types::*;
(
    input  logic        clk,
    input  logic        rst,

    // fetch lookup
    input  logic [31:0] pc,
    output logic        btb_hit,
    output logic [31:0] btb_target,
    output logic btb_unconditional,

    // validation update
    input  logic        update_valid,
    input  logic [31:0] update_pc,
    input  logic [31:0] update_target,
    input logic update_unconditional
);
    btb_entry_t entries[64];

    logic [5:0] index, update_index;

    assign index = pc[7:2];
    assign update_index = update_pc[7:2];

    // Combinational lookup
    assign btb_hit = entries[index].valid &&
                     entries[index].tag == pc[31:8];

    assign btb_target = entries[index].target;
    assign btb_unconditional = entries[index].unconditional;

    // Sequential update
    always_ff @(posedge clk) begin
        if (rst) begin
            for (integer i = 0; i < 64; i++) begin
                entries[i] <= '0;
            end
        end else if (update_valid) begin
            entries[update_index].valid <= 1'b1;
            entries[update_index].tag <= update_pc[31:8];
            entries[update_index].target <= update_target;
            entries[update_index].unconditional <= update_unconditional;
        end
    end

endmodule