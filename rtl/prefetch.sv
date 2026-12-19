module prefetch (
    input logic         clk,
    input logic         rst,
    
    input logic         line_buffer_valid, //addr and valid from line buffer
    input logic [31:0]  line_buffer_address,

    input logic         cache_req, //fetch is requesting from cache
    input logic         cache_ready, //cache is ready for a request

    output logic         prefetch_request, 
    output logic [31:0]  prefetch_address

);

    logic [31:0]    next_line_address;
    logic [31:0]    last_prefetch_address;
    logic           last_address_valid;
    logic           already_sent;

    assign next_line_address = line_buffer_address + 32'd32; // moves up 32 addresses which is 8 instructions
    assign prefetch_address = next_line_address; 

    assign already_sent = last_address_valid && (last_prefetch_address == next_line_address); //if this address has already been sent to the cache do nothing

    assign prefetch_request = line_buffer_valid && !already_sent && !cache_req; //fetch request get priority 

    always_ff @(posedge clk) begin //these registers prevent sending duplicate requests
        if (rst) begin
            last_address_valid <= 1'b0;  //valid alone needs to be 0 so address is garbage
        end else if (cache_ready && prefetch_request) begin
            last_prefetch_address <= next_line_address;
            last_address_valid <= 1'b1;
        end
    end
endmodule

