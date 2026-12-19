module mem_arbiter (
    input logic clk,
    input logic rst,

    input logic [31:0] icache_addr,
    input logic        icache_read, //icache is read only
    
    output logic [255:0] icache_rdata,
    output logic         icache_resp,

    input logic [31:0] dcache_addr,
    input logic        dcache_read,
    input logic        dcache_write,

    input logic [255:0]     dcache_wdata,
    output logic [255:0]    dcache_rdata,

    output logic  dcache_resp,

    //adapter ports 

    output logic [31:0] adapter_addr,
    output logic        adapter_read,
    output logic        adapter_write,

    output logic [255:0] adapter_wdata,
    input logic  [255:0] adapter_rdata,
    input logic          adapter_resp

);


typedef enum logic [1:0] {
    IDLE,
    DCACHE_OWN,
    ICACHE_OWN
} state_t;

state_t state, next_state;

always_ff @(posedge clk) begin
    if (rst) begin
        state <= IDLE;
    end else begin
        state <= next_state;
    end
end

always_comb begin

    icache_rdata = adapter_rdata;
    icache_resp = 1'b0;
    dcache_rdata = adapter_rdata;
    dcache_resp = 1'b0;

    adapter_addr = '0;
    adapter_read = 1'b0;
    adapter_write = 1'b0;

    adapter_wdata = '0;

    next_state = state;

    //next state logic
    case(state)
        IDLE: begin
            if (dcache_read || dcache_write) begin
                next_state = DCACHE_OWN; 
            end else if (icache_read) begin
                next_state = ICACHE_OWN;
            end
        end 

        DCACHE_OWN: begin
            if (adapter_resp) begin
                next_state = IDLE;
            end

        end

        ICACHE_OWN: begin 
            if (adapter_resp) begin
                next_state = IDLE;
            end
        end

        default: ;

    endcase


    //controlling output signals
    case(state)
        IDLE: begin
            if (dcache_read || dcache_write) begin
                adapter_addr = dcache_addr;
                adapter_read = dcache_read;
                adapter_write = dcache_write;
                adapter_wdata = dcache_wdata;
            end else if (icache_read) begin
                adapter_addr = icache_addr;
                adapter_read = icache_read;
            end

        end

        DCACHE_OWN: begin
            adapter_addr = dcache_addr;
            adapter_read = dcache_read;
            adapter_write = dcache_write;
            adapter_wdata = dcache_wdata;
            dcache_resp = adapter_resp;
        end


        ICACHE_OWN:begin

            adapter_addr = icache_addr;
            adapter_read = icache_read;
            icache_resp = adapter_resp;

        end

        default: ;



    endcase



end

endmodule