module RAS
import rv32im_types::*;
(
    input logic clk, 
    input logic rst,

    input logic push,
    input logic pop, 
    
    input logic [31:0] push_addr, //the address of instruction being pushed
    output logic [31:0] stack_top,

    output ras_ptr_t stack_ptr,

    //restore is for mispredictions that are caught 
    input logic restore,
    input ras_ptr_t restore_ptr,
    input logic restore_push,
    input logic [31:0] restore_addr

);

    logic [31:0] stack [ras_size];
    assign stack_top = stack[stack_ptr];

    always_ff @(posedge clk) begin

        if (rst) begin
            stack_ptr <= '0;
            stack <= '{default: '0};
        end else if (restore) begin //restore has priority over normal pops and pushes
            stack_ptr <= restore_ptr;
            if (restore_push) begin
                stack[restore_ptr] <= restore_addr;
            end
        end else if (push) begin
            stack_ptr <= stack_ptr + 1'b1;
            stack[ras_ptr_t'(stack_ptr + 1'b1)] <= push_addr;
        end else if (pop) begin
            stack_ptr <= stack_ptr - 1'b1; //decrementing with the output already set to the top pops the top
        end

    end

endmodule