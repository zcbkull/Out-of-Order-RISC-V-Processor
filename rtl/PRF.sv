module physical_reg_file 
import rv32im_types::*;
(
    input logic clk,
    input logic rst,

    input phys_reg_index_t prs1,
    input phys_reg_index_t prs2,

    input logic allocate,
    input phys_reg_index_t alloc_idx,
    input common_data_bus_t cdb, //from writeback so we can update data and ready bits of physical reg

    output phys_reg_entry_t src1,
    output phys_reg_entry_t src2,

    input  phys_reg_index_t exec_prs1,
    input  phys_reg_index_t exec_prs2,

    output phys_reg_entry_t exec_src1,
    output phys_reg_entry_t exec_src2
);
//This module stores the actual physical regs and outputs two src regs for the indicies passed in
//Also writes the data to the prd from the cdb and performs data forwarding if src=cdb.phy_reg 
    phys_reg_entry_t registers [num_phys_reg];

    always_comb begin
        src1 = registers[prs1]; //defaults
        src2 = registers[prs2];

        // x0 always reads as zero
        if (prs1 == '0)
            src1 = '{data: 32'b0, ready: 1'b1};

        if (prs2 == '0)
            src2 = '{data: 32'b0, ready: 1'b1};

        // forward data being written back this cycle
        if (cdb.valid && cdb.writes_rd && cdb.phys_reg != '0) begin
            if (prs1 == cdb.phys_reg)
                src1 = '{data: cdb.data, ready: 1'b1};

            if (prs2 == cdb.phys_reg)
                src2 = '{data: cdb.data, ready: 1'b1};
        end
    end

    always_comb begin
        exec_src1 = registers[exec_prs1];
        exec_src2 = registers[exec_prs2];

        if (exec_prs1 == '0)
            exec_src1 = '{data: 32'b0, ready: 1'b1};

        if (exec_prs2 == '0)
            exec_src2 = '{data: 32'b0, ready: 1'b1};

        if (cdb.valid && cdb.writes_rd && cdb.phys_reg != '0) begin
            if (exec_prs1 == cdb.phys_reg)
                exec_src1 = '{data: cdb.data, ready: 1'b1};

            if (exec_prs2 == cdb.phys_reg)
                exec_src2 = '{data: cdb.data, ready: 1'b1};
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            for (integer i = 0; i < num_phys_reg; i++) begin
                registers[i].data <= '0;
                registers[i].ready <= (i < num_arch_reg); //first x0-x31 arch regs ready at rst
            end
        end
        else begin
            // new allocated reg, need to set ready to 0 until data is ready
            if (allocate && alloc_idx != '0) begin
                registers[alloc_idx].ready <= 1'b0;
            end

            // execution writes back the result so we can mark data as ready
            if (cdb.valid && cdb.writes_rd && cdb.phys_reg != '0) begin
                registers[cdb.phys_reg].data <= cdb.data;
                registers[cdb.phys_reg].ready <= 1'b1;
            end
        end
    end

endmodule