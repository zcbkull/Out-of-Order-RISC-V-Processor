module fifo #(
    parameter  depth = 16,
    parameter  width = 106
)(
    input logic clk,
    input logic rst,
    input logic flush,
    input logic wr_en,
    input logic rd_en,
    input logic [width-1:0] write_data,
    output logic [width-1:0] read_data,
    output logic full,
    output logic empty,
    output logic [$clog2(depth + 1) - 1:0] occupancy
);
    localparam ptr_size = (depth > 1) ? $clog2(depth) : 1;
    localparam cnt_size = $clog2(depth + 1);
    logic [width-1:0] data [depth]; //data array

    localparam logic [ptr_size-1:0] last_index = ptr_size'(depth - 1); //makes wrap comparisons the same length as read and write pointers
    localparam logic [cnt_size-1:0] depth_count = cnt_size'(depth);

    logic [cnt_size-1:0] counter; //counts how many values in queue
    logic [ptr_size-1:0] wr_ptr, rd_ptr;
    logic [ptr_size-1:0] next_wr_ptr, next_rd_ptr;

    assign full = (counter==depth_count);
    assign empty = (counter=='0);
    assign read_data = data[rd_ptr]; //need to make this combinational because decode is also comb
    //At the end of first fetch cycle fifo holds the new instr
    //Before the next cycle, decode reads this read_data and makes decoded_inst 
    //and rename also combinationally renames and updates properly at the next clk edge 

    assign occupancy = counter; //so the fetch stage knows the depth of the fifo

    always_comb begin
        next_rd_ptr = (rd_ptr == last_index)? '0 : rd_ptr+1'b1;
        next_wr_ptr = (wr_ptr == last_index)? '0 : wr_ptr+1'b1;
    end


    always_ff @(posedge clk) begin
        if (rst || flush) begin
            counter<='0;
            
            wr_ptr<='0;
            rd_ptr<='0;
        end

        else begin
            if (wr_en && !full) begin 
                data[wr_ptr] <= write_data;
                wr_ptr <= next_wr_ptr;
            end
            if (rd_en && !empty) begin
                rd_ptr<=next_rd_ptr;
            end

            case ({wr_en && !full, rd_en && !empty})
                2'b10: counter <= counter + 1'b1;
                2'b01: counter <= counter - 1'b1;
                default: counter <= counter;
            endcase

        end
    end

endmodule

