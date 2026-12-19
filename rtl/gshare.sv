module gshare (
    input logic         clk, 
    input logic         rst,

    
    input logic [31:0]  pc, //pc for PHT

    output logic        prediction, //actual prediction
    output logic [9:0]  chosen_pht_index, //carried pht index

    input logic [9:0]   update_pht_index, //the carried index of a branch resolving
    input logic         branch_result, //result of the branch resolves
    input logic         update_valid //high when branch is resolving

);



    logic [9:0] global_history_reg; //same size as the PHT index

    // FOR ALL FUTURE REFERENCE TAKEN = 1, NOT TAKEN = 0 /////////////////////////////

    // 11: strongly taken, 10: weakly taken, 01: weakly not taken, 00: strongly not taken

    // logic [1:0] pattern_history_table [1024]; // 2 bit saturating counter 
    logic [7:0] pht_row [256]; // 4 2 bit counters per row

    logic [7:0] old_row, new_row; //need to update the whole row at once so we can clock gate the 8 bit signal

    
    logic [9:0] pht_index;

    logic [9:0] sliced_pc;
    assign sliced_pc = pc[11:2]; //bottom two bits are always 00
    
    assign pht_index = global_history_reg ^ sliced_pc;
    // assign prediction = pattern_history_table[pht_index][1]; //choose the MSB of the selected index
    
    assign chosen_pht_index = pht_index;

    logic [1:0] old_counter;
    logic [1:0] new_counter;

    assign prediction = pht_row[pht_index[9:2]][{pht_index[1:0], 1'b1}]; // prediction comes from the msb of each 2 bit pair and [1:0] of the index decides that pair
    
    assign old_row = pht_row[update_pht_index[9:2]];
    assign old_counter = old_row[{update_pht_index[1:0], 1'b0} +: 2];

    always_comb begin
        new_counter = old_counter; //avoid a latch

        if (branch_result && old_counter != 2'b11) begin
            new_counter =  old_counter + 2'b01;
        end else if (!branch_result && old_counter != 2'b00) begin
            new_counter =  old_counter - 2'b01;
        end
    
    end

    always_comb begin
        new_row = old_row;
        new_row[{update_pht_index[1:0], 1'b0} +: 2] = new_counter;
    end

    logic [255:0] row_we; //need to decode the row we are writing to outside of the for loop to avoid lint and syn errors
    assign row_we = update_valid ? (256'b1 << update_pht_index[9:2]) : '0;

    always_ff @(posedge clk) begin
        for (integer unsigned r = 0; r < 256; r++) begin
            if (rst) begin
                pht_row[r] <= 8'b01010101; // reset to weakly not taken states
            end else if (row_we[r]) begin
                pht_row[r] <= new_row;
            end
        end
    end

    always_ff @(posedge clk) begin

        if (rst) begin
            // pattern_history_table <= '{default:  2'b01}; //01 is weakly not taken
            global_history_reg <= '0; //might change the size later
        end else if (update_valid) begin
                 
            // pattern_history_table[update_pht_index] <= new_counter;

            global_history_reg <= {global_history_reg[8:0], branch_result}; //shifts in the branch result into the GHR
        
        end
        
    end

endmodule