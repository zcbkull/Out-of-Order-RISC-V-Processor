module reservation_station
import rv32im_types::*;
#(parameter res_size = 8)
(
    input logic     clk,
    input logic     rst,
    input logic     flush,

    input logic             dispatch_valid,
    input renamed_inst_t    res_station_entry,
    
    output logic            full,

    output renamed_inst_t       res_station_output,

    input common_data_bus_t     cdb_in,

    output logic                issue_valid,  //ready valid handshake with the issue module
    input logic                 issue_ready
);

    renamed_inst_t          reservation_entries[res_size]; //array of instructions and valid array 
    logic [res_size - 1:0]  slots_valid; //use one hot to find lowest available slot;

    logic cdb_important;
    assign cdb_important = cdb_in.valid && cdb_in.writes_rd; //we care about the cdb input if it is valid and is writing to a physical register




    ////////////////// Logic to find the lowest invalid index ////////////////////

    logic [res_size - 1:0] lowest_free_slot; //one hot vector

    always_comb begin  
        lowest_free_slot = ~slots_valid & (slots_valid + 1'b1); // want to pick the lowest 0 in the array
        full = &slots_valid; //full if all slots are valid
    end

    ////////////// Same cycle write and read //////////////////////////////////////////

    renamed_inst_t entry_with_cdb_write;

    always_comb begin 
        entry_with_cdb_write = res_station_entry;

        if (cdb_important && (cdb_in.phys_reg == entry_with_cdb_write.prs1)) begin
            entry_with_cdb_write.prs1_ready = 1'b1;
        end if (cdb_important && (cdb_in.phys_reg == entry_with_cdb_write.prs2)) begin
            entry_with_cdb_write.prs2_ready = 1'b1;
        end
    end

    //////////////// Logic to find the lowest Ready Index //////////////////////////////////////

    logic [res_size - 1:0] ready_entries; // vector of what slots are ready
    logic [res_size - 1:0] issue_lowest_index; //one hot
    logic prs1_forward;
    logic prs2_forward;

    always_comb begin 
        ready_entries = '0;
        issue_lowest_index = '0;
        
        for (integer i = 0; i < res_size; i++) begin   
            prs1_forward = reservation_entries[i].prs1_ready || (cdb_important && (reservation_entries[i].prs1 == cdb_in.phys_reg));
            prs2_forward = reservation_entries[i].prs2_ready || (cdb_important && (reservation_entries[i].prs2 == cdb_in.phys_reg));

            ready_entries[i] = slots_valid[i] && prs1_forward && prs2_forward;
        end

        issue_lowest_index = ready_entries & (~ready_entries + 1'b1); //finds the lowest 1 in the ready array;
        issue_valid = |ready_entries;

        res_station_output = '0;
        for (integer i = 0; i < res_size; i++) begin
            if (issue_lowest_index[i]) begin
                res_station_output = reservation_entries[i];
            end
        end
    end

    

    logic dispatch_transaction;
    logic issue_transaction;

    assign dispatch_transaction = dispatch_valid && !full;
    assign issue_transaction = issue_valid && issue_ready;

    

    always_ff @(posedge clk) begin

        if (rst || flush) begin
            slots_valid <= '0; //every slot is invalid
        end else begin

            /////////////////// CDB TO REGISTERS////////////////////////

            for (integer i = 0; i < res_size; i++) begin
                if (cdb_important && slots_valid[i]) begin
                    if (reservation_entries[i].prs1 == cdb_in.phys_reg) begin
                        reservation_entries[i].prs1_ready <= 1'b1;
                    end
                    if (reservation_entries[i].prs2 == cdb_in.phys_reg) begin //could have the same prs1 & prs2
                        reservation_entries[i].prs2_ready <= 1'b1;
                    end
                end
            

                if (issue_transaction && issue_lowest_index[i]) begin //if the instruction has left then we set that index to invalid
                    slots_valid[i] <= 1'b0;
                end

                if (dispatch_transaction && lowest_free_slot[i]) begin
                    reservation_entries[i] <= entry_with_cdb_write;
                    slots_valid[i] <= 1'b1;
                end
            end
        end

    end
        
endmodule