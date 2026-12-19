module fu_arbiter
import rv32im_types::*;
(
    input common_data_bus_t alu_cdb,
    input common_data_bus_t md_cdb,
    input common_data_bus_t branch_cdb,
    input common_data_bus_t lsq_cdb,

    output logic branch_sel,
    output logic alu_sel,
    output logic md_sel,
    output logic lsq_sel,
    output common_data_bus_t cdb
);

always_comb begin
    cdb = '0;
    alu_sel = 1'b0;
    md_sel = 1'b0;
    branch_sel = 1'b0;
    lsq_sel = 1'b0;

    //current priority: branch -> lsq -> mul/div -> alu
   
    if (branch_cdb.valid) begin
        cdb = branch_cdb;
        branch_sel = 1'b1;
    end
    else if (lsq_cdb.valid) begin
        cdb = lsq_cdb;
        lsq_sel = 1'b1;
    end
    else if (md_cdb.valid) begin
        cdb = md_cdb;
        md_sel = 1'b1;
    end
    else if (alu_cdb.valid) begin
        cdb = alu_cdb;
        alu_sel = 1'b1;
    end
    
end

endmodule