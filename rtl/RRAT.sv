module RRAT
import rv32im_types::*;
(
    input logic clk,
    input logic rst,

    input logic commit_we,
    input logic [4:0] arch_rd,
    input phys_reg_index_t phys_rd,

    output phys_reg_index_t committed_map[num_arch_reg]
);
phys_reg_index_t rrat_entries[num_arch_reg];

always_comb begin //combinationally updates RRAT for ex a JAL inst needs to write to reg even in mispredict branch destination
    committed_map = rrat_entries;

    if (commit_we && arch_rd != '0)
        committed_map[arch_rd] = phys_rd;
end

always_ff @(posedge clk) begin
    if (rst) begin
        for (integer i = 0; i < num_arch_reg; i++)
            rrat_entries[i] <= phys_reg_index_t'(i);
    end else begin
        rrat_entries <= committed_map;
    end
end

endmodule