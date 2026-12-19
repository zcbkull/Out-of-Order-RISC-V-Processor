module cacheline_adapter (
    input   logic           clk,
    input   logic           rst,

    input   logic [31:0]    dfp_addr,
    input   logic           dfp_read,
    output  logic [255:0]   dfp_rdata,
    output  logic           dfp_resp,

    //new signals for writing to memory
    input logic dfp_write,
    input logic [255:0] dfp_wdata,

    output logic dram_write,
    output logic [63:0] dram_wdata,

    ///////////////////////////////////////

    input   logic           dram_ready,
    input   logic [31:0]    dram_raddr,
    input   logic [63:0]    dram_rdata,
    input   logic           dram_rvalid,
    output  logic [31:0]    dram_addr,
    output  logic           dram_read

    
);

logic       [1:0]       burst_count;
logic       [31:0]      stored_addr;
logic       [255:0]     stored_cacheline;

logic dram_good_return;
assign dram_good_return = dram_rvalid && (dram_raddr == stored_addr); // means the returning addr and data is the one we asked for

typedef enum logic [1:0]{
    IDLE,
    READ,
    WRITE, //NEW STATE added
    RESP
} state_t;

state_t state, next_state;

always_comb begin
    next_state = state;

    dram_addr = stored_addr;
    dram_read = 1'b0;
    dfp_resp = 1'b0;
    dfp_rdata = stored_cacheline;

    dram_write = 1'b0;
    dram_wdata = '0;

    case (state)

        //idle waits until dfp_read & dram_read is asserted and it stores the cachline address
        IDLE: begin
            dram_addr = dfp_addr;
            dram_read = dfp_read && !rst;

            if (dfp_read && dram_ready && !rst) begin
                next_state = READ;
            end else if (dfp_write && dram_ready && !rst) begin
                next_state = WRITE;
            end
        end

        //read reads from dram_rdata and stores the cacheline
        READ: begin
            if (dram_good_return && burst_count == 2'd3) begin
                next_state = RESP;
            end
        end

        WRITE: begin

            dram_write = 1'b1;
            dram_wdata = dfp_wdata[burst_count * 64 +: 64];
            if (burst_count == 2'd3) begin
                next_state = RESP;
            end
        
        end

        //asserts dfp_resp, indicating that the read is complete
        RESP: begin
            dfp_resp = 1'b1;
            next_state = IDLE;
        end

        default: next_state = IDLE;
    endcase
end

always_ff @ (posedge clk) begin
    if (rst) begin
        state <= IDLE;
        stored_addr <= '0;
        stored_cacheline <= '0;
        burst_count <= '0;
    end
    else begin
        state <= next_state;

        case (state)

            IDLE: begin
                stored_addr <= dfp_addr;
                burst_count <= 2'd0;
            end

            READ: begin
                if (dram_good_return) begin
                    stored_cacheline <= {dram_rdata, stored_cacheline[255:64]};
                    if (burst_count == 2'd3) begin
                        burst_count <= 2'd0;
                    end else begin
                        burst_count <= burst_count + 2'd1;
                    end
                end 

            end

            WRITE: begin
                if (burst_count == 2'd3) begin
                    burst_count <= 2'd0;
                end else begin
                    burst_count <= burst_count + 2'd1;
                end
            end

            RESP: begin

            end

        endcase

        
    end
end

        // if (state == IDLE && dfp_read && dram_ready && !rst) begin
        //     //store the cacheline address and initialize burst_count
        //     stored_addr <= dfp_addr;
        //     burst_count <= 2'd0;
        // end

        // if (state == READ && dram_good_return) begin
        //     //shift in dram_rdata into stored_cacheline 4 times
        //     stored_cacheline <= {dram_rdata, stored_cacheline[255:64]};

        //     if (burst_count == 2'd3) begin
        //         burst_count <= 2'd0;
        //     end
        //     else begin
        //         burst_count <= burst_count + 2'd1;
        //     end
        // end



endmodule