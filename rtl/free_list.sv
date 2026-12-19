module free_list
import rv32im_types::*;
(
    input logic clk,
    input logic rst,

    input logic flush,
    input phys_reg_index_t committed_reg_map[num_arch_reg],

    input logic pop,
    input logic push,
    input phys_reg_index_t push_phys_reg,
    output phys_reg_index_t free_phys_reg,

    output logic empty,
    output logic full
);

    logic [num_phys_reg-1:0] free_bitmap;
    logic [num_phys_reg-1:0] occupied;

    assign empty = (free_bitmap == '0);
    assign full = ($countones(free_bitmap) == free_list_size);

    // Select the lowest available physical register
    logic [7:0] group_has_free;     //tree priority encoder
    logic [2:0] low_group, low_bit; 
    logic [7:0] group_bits;        

    logic found_group, found_bit;

    always_comb begin
        for (integer g = 0; g < 8; g++)
            group_has_free[g] = |free_bitmap[g*8 +: 8];

        low_group = '0;
        for (integer g = 7; g >= 0; g--)
            if (group_has_free[g]) low_group = 3'($unsigned(g));

        group_bits = free_bitmap[low_group*8 +: 8];

        low_bit = '0;
        for (integer b = 7; b >= 0; b--)
            if (group_bits[b]) low_bit = 3'($unsigned(b));

        free_phys_reg = {low_group, low_bit};
    end

    // Identify physical registers in the RRAT
    always_comb begin
        occupied = '0;

        for (integer i = 0; i < num_arch_reg; i++)
            occupied[committed_reg_map[i]] = 1'b1;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            for (integer i = 0; i < num_phys_reg; i++)
                free_bitmap[i] <= (i >= num_arch_reg);
        end
        else if (flush) begin
            free_bitmap <= ~occupied;
        end
        else begin
            // Return old physical register at commit
            if (push && push_phys_reg != '0)
                free_bitmap[push_phys_reg] <= 1'b1;

            // Allocate physical register at dispatch
            if (pop && !empty)
                free_bitmap[free_phys_reg] <= 1'b0;
        end
    end

endmodule
