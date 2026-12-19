module rat
import rv32im_types::*; 
(
    input logic clk,
    input logic rst,
    input logic flush,
    input phys_reg_index_t committed_reg_map[num_arch_reg],
    input arch_reg_index_t rs1,
    input arch_reg_index_t rs2,
    input arch_reg_index_t rd,
    input logic allocate,
    input phys_reg_index_t new_prd, //from free list

    output phys_reg_index_t prs1,
    output phys_reg_index_t prs2,
    output phys_reg_index_t old_prd
);
//The Register Alias Table returns the latest mapping between arch registers and physical regs
//It also supports allocating a new mapping using a free physical reg input from the free list
rat_entry_t rat [num_arch_reg];

assign prs1 = rat[rs1].phys_reg;
assign prs2 = rat[rs2].phys_reg;
assign old_prd = rat[rd].phys_reg; 
//old prd is needed so when we commit we can free the old mapping for the destination register because future instructions will use the current new mapping
//need to make sure old_prd is recorded in ROB so we can use in commit stage

always_ff @(posedge clk) begin
    if (rst) begin
        for (integer i=0; i<num_arch_reg; i++) begin
            rat[i].phys_reg <= phys_reg_index_t'(i);
        end
    end else if (flush) begin
        for (integer i = 0; i < num_arch_reg; i++)
            rat[i].phys_reg <= committed_reg_map[i];
    end else if (allocate && (rd!='0))
        rat[rd].phys_reg <= new_prd;
end
endmodule