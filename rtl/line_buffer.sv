module line_buffer (

    input logic             clk, 
    input logic             rst, 

    //from fetch module
    input logic [31:0]      fetch_pc, //the pc that checks if the instruction is in the line buffer
    output logic            hit, 
    output logic [31:0]     output_instruction,

    input logic             input_valid, //from I cache
    input logic             input_is_prefetch,
    input logic [31:0]      input_address,
    input logic [255:0]     input_data,

    output logic            prefetch_valid, //outputs to the prefetch 
    output logic [31:0]     prefetch_address 


);

//////////////ALL OF THIS IS ONE WAY (NOT SUPERSCALER)////////////////////////////

//should change later on 

    logic [255:0]       data_reg;
    logic [26:0]        tag; //there is no index anymore so tag can be 27 bits
    logic               valid;
    logic [2:0]         word_index;

    

    always_ff @(posedge clk) begin
        if (rst) begin
            valid <= 1'b0; //only valid needs to go to zero 
        end else if (input_valid && !input_is_prefetch) begin//set not is_prefetch so prevent overwriting a line we still need
            data_reg <= input_data;
            tag <= input_address[31:5];
            valid <= 1'b1;
        end 
    end

    assign hit = valid && (tag == fetch_pc[31:5]);
    assign word_index = fetch_pc[4:2];

    assign output_instruction = data_reg[word_index*32 +: 32];

    assign prefetch_valid = valid;
    assign prefetch_address = {tag, 5'b0};
endmodule


