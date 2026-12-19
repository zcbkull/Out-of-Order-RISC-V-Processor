module icache #(
    // 1 = next line for icache
    //2 = stride for d cache
    parameter PREFETCH = 0, // whether or not we have prefetching for dcache and i cache
    parameter BANKS = 1     // adjustable numbers of banks for dcache and icache
) ( //needed to increase the number of banks to increate cache size without impacting access time
    input   logic           clk,
    input   logic           rst,

    // cpu side signals
    input   logic   [31:0]  ufp_addr,
    input   logic   [3:0]   ufp_rmask,
    input   logic   [3:0]   ufp_wmask,
    output  logic   [31:0]  ufp_rdata,
    input   logic   [31:0]  ufp_wdata,
    output  logic           ufp_resp,
    output  logic           ufp_accept, 

    // memory side signals
    output  logic   [31:0]  dfp_addr, 
    output  logic           dfp_read, //for allocate
    output  logic           dfp_write,
    input   logic   [255:0] dfp_rdata,
    output  logic   [255:0] dfp_wdata,
    input   logic           dfp_resp,

    // stride prefetch signals

    input logic pf_request_valid,
    input logic [31:0] pf_request_addr,
    output logic pf_request_ready


);

    ///Offset is 5 bits 4:0 
    //index is 4 bits 8:5
    //tag is 23 bits 31:9

    // logic [4:0] offset; 
    logic [3:0] index;
    logic [22:0] tag;
    logic [2:0] word_offset; //each read pulls a word and there are 8 words in 256 bit line

    //all of the arrays for the SRAM 

    logic [3:0] data_csb;
    logic [3:0] data_web;
    logic [31:0] data_wmask [4]; //need for arrays for the 4 way
    logic [255:0] data_din [4];
    logic [255:0] data_dout [4];

    logic [3:0] tag_csb;
    logic [3:0] tag_web;
    logic [22:0] tag_din [4];
    logic [22:0] tag_dout [4];

    logic [3:0] valid_csb; //with signal bit singals like valid, csb, web its easier to use packed arrays 
    logic [3:0] valid_web;
    logic [3:0] valid_din;
    logic [3:0] valid_dout;
     
///////////Pipeline Registers//////////////////////////////////////


    logic [31:0] pipeline_addr; //pipeline registers
    logic [31:0] pipeline_wdata;
    logic [3:0] pipeline_wmask;

    logic pipeline_valid; //is the data in the pipeline register valid 

    logic [22:0] pipeline_tag;
    logic [3:0] pipeline_index;
    logic [4:0] pipeline_offset;
    logic [2:0] pipeline_word_offset;

    assign pipeline_index = pipeline_addr[8:5];

    logic [4:0] pipeline_set; 
    assign pipeline_set = (BANKS == 2) ? pipeline_addr[9:5] : {1'b0, pipeline_addr[8:5]}; 
    assign pipeline_tag = pipeline_addr[31:9];
    assign pipeline_offset = pipeline_addr[4:0];
    assign pipeline_word_offset = pipeline_addr[4:2];


/////////////////////////////////////////////////////////////////////////


////////////////Next State FF/////////////////////////////////////

    
    typedef enum logic [1:0] {
        run, writeback, allocate, read // idle and hit are both in run because we are always moving forward 
    } state_t; //

    state_t state, next_state;

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= run;
        end else begin
            state <= next_state;
        end
    end
//////////////////////////////////////////////////////////////////////

////////////////////Hit Vector + Logic ///////////////////////////////

    logic [3:0] hit_vector;
    logic is_hit;
    logic [1:0] hit_way;

    always_comb begin //hit logic

        hit_vector[0] = valid_dout[0] && (tag_dout[0] == pipeline_tag); //significantly reduces the WNS from what I had beofre
        hit_vector[1] = valid_dout[1] && (tag_dout[1] == pipeline_tag);
        hit_vector[2] = valid_dout[2] && (tag_dout[2] == pipeline_tag);
        hit_vector[3] = valid_dout[3] && (tag_dout[3] == pipeline_tag);

        is_hit = |hit_vector; //ors all four bits into a single bit
        
        case (hit_vector) //hit vector is one hot
            4'b0001: hit_way = 2'd0;
            4'b0010: hit_way = 2'd1;
            4'b0100: hit_way = 2'd2;
            4'b1000: hit_way = 2'd3;
            default: hit_way = 2'd0;   // missed
        endcase
    end

    logic pipelined_hit;

    logic pf_busy;   //prefetch info
    logic pf_valid;   //is the line valid
    logic [26:0] pf_line;    //lines addresss
    logic [255:0] pf_data;    // line buffer for the prefetcher
    logic pf_hit;     
    logic alloc_done; // miss is written this cycle


    logic pf_duplicate; // the line we want is already in the buffer
    logic search_ok; // ok to check the cache this cycle
    logic search_start; // read the tags in the cache 
    logic search_q;  //delayed start signal
    logic [26:0] search_line;
    logic search_hit; // line is already in the cache
    logic search_go;  //start the prefetch read

    assign pipelined_hit = pipeline_valid && is_hit && (state == run);

    logic [3:0] input_index;
    logic writing;
    assign writing = pipeline_valid && (pipeline_wmask != 4'b0000); //the pipeline register has a valid write in it
    assign input_index = search_start ? pf_request_addr[8:5] : (state == run && !writing) ? ufp_addr[8:5] : pipeline_index; //input to all arrays want old address so non writes can go faster but need register index when writing

    logic input_bank; // the bank 1 or 2
    assign input_bank = (BANKS == 2) && (search_start ? pf_request_addr[9] : ((state == run && !writing) ? ufp_addr[9] : pipeline_addr[9])); // bank uses 9th bit extra index bit


///////////////////////////////////////////////////////////////////////

/////////////////// Accept Logic //////////////////////////////////////

    logic accept; //means that the register is available to take new data (should be replaced by MSHR later)

    logic request; //whenever the input is a read or a write

    assign request = (ufp_rmask != 4'b0000) || (ufp_wmask != 4'b0000);

    assign accept = (!pipeline_valid || pipelined_hit) && state == run && request;

    assign ufp_accept = accept;

    assign pf_duplicate = (pf_busy || pf_valid) && (pf_request_addr[31:5] == pf_line);
    assign search_ok = (state == run) && !request && !writing && !(pipeline_valid && !is_hit) && !pf_busy && !search_q;
    assign pf_request_ready = (PREFETCH == 2) && (pf_duplicate || search_ok);
    assign search_start = (PREFETCH == 2) && pf_request_valid && search_ok && !pf_duplicate;

    

/////////////////////////////////////////////////////////////////////////

////////////////// Register FF //////////////////////////////////////////

    always_ff @(posedge clk) begin
        if (rst) begin
            pipeline_addr <= '0;
            pipeline_wdata <= '0;
            pipeline_wmask <= '0;
            pipeline_valid <= 1'b0;
        end else if (accept) begin
            pipeline_valid <= 1'b1;
            pipeline_addr <= ufp_addr;
            pipeline_wdata <= ufp_wdata;
            pipeline_wmask <= ufp_wmask;
        end else if (ufp_resp && !request) begin
            pipeline_valid <= 1'b0; //if the last instruction is gone and nothing new came in then set the reg valid to 0

        end
    end

////////////////////////////////////////////////////////////////////////////////

//////////////////////// PLRU //////////////////////////////////////////////////

    //PLRU structure ---------
    // LRU = {L2, L1, L0}
    // L0 is read first and chooses between ways 0/1 or 2/3
    // if L0 is 0, then L1 chooses between ways 0 and 1
    // if L0 is 1, then L2 chooses between ways 2 and 3


    logic [2:0] lru_reg [32]; 
    logic [2:0] lru_old; 
    logic [2:0] lru_new;
    logic lru_web;
    logic [1:0] lru_way; //chooses way of the four to be evicted
    //different from lru way
    logic [1:0] choosen_way; //which way was accessed so the new lru can be modified

    assign lru_old = lru_reg[pipeline_set]; 
    // assign choosen_way = hit_way; //error cause double assignmnet hope this doesnt break anything


    always_comb begin //lru next state logic
        lru_new = lru_old;

        lru_new[0] = ~choosen_way[1]; //if we went left last time go right next time and vice versa

        if(choosen_way[1] == 1'b0)begin //if I went left
            lru_new[1] = ~choosen_way[0]; //if you went left then update b1 to be the opposite way
        end else begin
            lru_new[2] = ~choosen_way[0]; //same thing
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            lru_reg <= '{default: '0};
        end else if (lru_web) begin
            lru_reg[pipeline_set] <= lru_new; 
        end
    end

    always_comb begin //PLRU
        if (lru_old[0] == 0) begin
            if (lru_old[1] == 0) begin
                lru_way = 2'b00; //way 0
            end else begin
                lru_way = 2'b01; //way 1
            end
        end else begin
            if (lru_old[2] == 0) begin
                lru_way = 2'b10; //way 2
            end else begin
                lru_way = 2'b11; //way 3
            end
        end
    end

/////////////////////////////////////////////////////////////////////////////

////////////////////// Dirty Bits ///////////////////////////////////////////

    logic [3:0] dirty_bit [32]; // 32 sets now

    always_ff @(posedge clk) begin
        if (rst) begin
            dirty_bit <= '{default: '0};
        end else if (state == run && pipelined_hit && pipeline_wmask != 4'b0000) begin
            dirty_bit[pipeline_set][hit_way] <= 1'b1; 
        end else if (alloc_done) begin // CHANGED: WAS state == allocate && dfp_resp
            dirty_bit[pipeline_set][lru_way] <= 1'b0; //using saved addr instead of index significantly improved my WNS
        end
    end

////////////////////////////////////////////////////////////////////////////

///////////////// Next State Logic /////////////////////////////////////////

    always_comb begin //next state logic
        next_state = state;
        case (state)
            run: begin
                
                // dont need to worry about it its a hit b/c we would stay in run

                if(accept && writing) begin 
                    next_state = read;
                end else if (pipeline_valid && !pipelined_hit) begin //if not a hit and a valid miss

                    
                    if (valid_dout[lru_way] && dirty_bit[pipeline_set][lru_way]) begin 
                        next_state = writeback;
                    end else begin
                        next_state = allocate;
                    end
                end //else stay in run
            end
            writeback: begin
                if (dfp_resp && !pf_busy) begin //leave writeback and allocate when the main memory data arrives
                    next_state = allocate;
                end
                
            end
            allocate: begin
                if (alloc_done) begin 
                    next_state = read; //h
                end
            
            end

            read: begin
                next_state = run;
            end
            default: next_state = run;
        endcase
    end

///////////////////////////////////////////////////////////////////////////////

////////////////////// Controls ///////////////////////////////////////////////
    
    always_comb begin //control signals and outputs

        data_csb = 4'b1111;
        data_web = 4'b1111;
        tag_csb = 4'b1111;
        tag_web = 4'b1111;
        valid_csb = 4'b1111;
        valid_web = 4'b1111;
    
        lru_web = 1'b0;

        ufp_rdata = 32'b0;
        ufp_resp = 1'b0;

        dfp_addr = 32'b0;
        dfp_read = 1'b0;
        dfp_write = 1'b0;
        dfp_wdata = 256'b0;
        
        data_din    = '{default: '0};  //need this to avoid for loop problem
        data_wmask  = '{default: '0};
        tag_din     = '{default: '0};
        valid_din  = '0; 

        choosen_way = hit_way;

        // csb: Active low chip select, assert this when you need to read or write.
        // web: Active low write enable, assert for writing and deassert for reading
        // wmask: Active high write enable for each byte. Will be ignored if web is deasserted.

        case (state)
            
            run: begin
                    //writes ufp_data 8 times into data_din

                if (pf_busy) begin                  // prefetch is using the read port
                    dfp_read = 1'b1;                
                    dfp_addr = {pf_line, 5'b00000};
                end                                 

                ufp_rdata = data_dout[hit_way][pipeline_word_offset*32 +: 32]; //same as before 
                
                data_din = '{default: {8{pipeline_wdata}}}; //prehave this because writes only happen when web is high

                data_wmask[0][pipeline_word_offset*4 +: 4] = pipeline_wmask;
                data_wmask[1][pipeline_word_offset*4 +: 4] = pipeline_wmask;
                data_wmask[2][pipeline_word_offset*4 +: 4] = pipeline_wmask;
                data_wmask[3][pipeline_word_offset*4 +: 4] = pipeline_wmask;

                

                if (pipelined_hit) begin //just because we go to hit doesn't mean these was an actual hit
                    ufp_resp = 1'b1;
                    
                    lru_web = 1'b1;
                    if (pipeline_wmask != 4'b0000) begin
                        data_csb[hit_way] = 1'b0;   // only csb/web need to know which way hit
                        data_web[hit_way] = 1'b0;
                    end
                end
                if (accept && !writing) begin //if we have a good new instruction and aren't currently writing want to refresh all arrays so it can read faster
                    data_csb = 4'b0000;
                    tag_csb = 4'b0000;
                    valid_csb = 4'b0000;

                end

                if (search_start) begin
                    tag_csb = 4'b0000;
                    valid_csb = 4'b0000;
                end

            end
            writeback: begin

                if (pf_busy) begin //if we are prefetching we want to finish that before we do anything else
                    dfp_read = 1'b1;
                    dfp_addr = {pf_line, 5'b00000};
                end else begin

                    dfp_write = 1'b1;
                    dfp_wdata = data_dout[lru_way];
                    dfp_addr = {tag_dout[lru_way], pipeline_index, 5'b00000}; //needs the old tag, index is the same, and needs to be bit aligned
                end
            end
            allocate: begin

                if (pf_busy) begin                     //finsish the prefetch
                    dfp_read = 1'b1;                  
                    dfp_addr = {pf_line, 5'b00000};   
                end else if (!pf_hit) begin           
                    dfp_read = 1'b1;

                    dfp_addr = {pipeline_addr[31:5], 5'b00000}; //needs the bottom 5 to be zerod out
                end                                   

                if (alloc_done) begin 

                    tag_din[lru_way] = pipeline_tag;
                    valid_din[lru_way] = 1'b1;
                    data_din[lru_way] = pf_hit ? pf_data : dfp_rdata; 
                    data_wmask[lru_way] = '1; //we want to write to every byte so we need all ones here 

                    data_csb[lru_way] = 1'b0;
                    data_web[lru_way] = 1'b0;
                    tag_csb[lru_way] = 1'b0;
                    tag_web[lru_way] = 1'b0;
                    valid_csb[lru_way] = 1'b0;
                    valid_web[lru_way] = 1'b0;

                    
                    
                end
            end

            read: begin
                if (pf_busy) begin                  
                    dfp_read = 1'b1;                
                    dfp_addr = {pf_line, 5'b00000}; 
                end                                 
                
                data_csb = 4'b0000;
                tag_csb = 4'b0000;
                valid_csb = 4'b0000;

            end

            default: begin
            end
        endcase
    end
///////////////////////////////////////////////////////////////////////////


    // assign offset = ufp_addr[4:0];
    // assign index = (state == idle) ? ufp_addr[8:5] : saved_addr[8:5]; //uses the pipeline register 
    // assign tag = saved_addr[31:9];
    // assign word_offset = saved_addr[4:2]; //chooses which of the 8 words is choosen




    // logic dirty_in;
    
    // logic dirty_we;

    // always_ff @(posedge clk) begin
    //     if (rst) begin
            
    //             dirty_bit <= '{default: '0}; //need to use this way because a for loop was always going to have a width mismatch warning
            
    //     end else if (dirty_we) begin
    //         dirty_bit[saved_addr[8:5]][choosen_way] <= dirty_in;
    //     end
    // end

    

   

    assign pf_hit = (PREFETCH != 0) && pf_valid && (pf_line == pipeline_addr[31:5]);       //prefetch hit logic   
    assign alloc_done = (state == allocate) && (pf_hit || (!pf_busy && dfp_resp));        
    
    generate if (PREFETCH == 1) begin : gen_next_line_prefetch //avoids a syn warning
    always_ff @(posedge clk) begin 
        if (rst) begin
            pf_busy <= 1'b0;
            pf_valid <= 1'b0;
            pf_line <= '0;
            pf_data <= '0;
        end else begin 
            if (pf_busy && dfp_resp) begin
                pf_busy <= 1'b0;
                pf_valid <= 1'b1;
                pf_data <= dfp_rdata;
            end
            if (alloc_done) begin //after every miss, fetch the next line
                pf_busy <= 1'b1;
                pf_valid <= 1'b0;
                pf_line <= pipeline_addr[31:5] + 27'd1;
            end
        end
    end
    end else if (PREFETCH == 2) begin : gen_stride_prefetch
        always_ff @(posedge clk) begin
            if (rst) begin
                pf_busy <= 1'b0;
                pf_valid <= 1'b0;
                pf_line <= '0;
                pf_data <= '0;
            end else begin
                if (pf_busy && dfp_resp) begin
                    pf_busy <= 1'b0;
                    pf_valid <= 1'b1;
                    pf_data <= dfp_rdata;
                end
                if (alloc_done && pf_hit) begin
                    pf_valid <= 1'b0; //line moved from buffer into cache
                end 
                if (state == writeback && !pf_busy && dfp_addr[31:5] == pf_line)
                    pf_valid <= 1'b0;
                if (search_go) begin
                    pf_busy <= 1'b1;
                    pf_valid <= 1'b0;
                    pf_line <= search_line;
                end
            end


        end
    end else begin : g_no_prefetch 
        assign pf_busy = 1'b0;  
        assign pf_valid = 1'b0; 
        assign pf_line = '0;   
        assign pf_data = '0;    
    end endgenerate             

    logic [255:0] data_dout_b [2][4]; //array for each bank
    logic [22:0]  tag_dout_b  [2][4]; 
    logic [3:0]   valid_dout_b [2];   

    always_ff @(posedge clk) begin
        if (rst) begin
            search_q <= 1'b0;
            search_line <= '0;
        end else begin
            search_q <= search_start;
            if (search_start)
                search_line <= pf_request_addr[31:5];
        end
    end

    always_comb begin 
        search_hit = 1'b0; //cheching for hits when searching the cache, same as above just optimized a bit
        for (integer i = 0; i < 4; i++) begin 
            if (valid_dout_b[(BANKS == 2) ? search_line[4] : 1'b0][i] && tag_dout_b[(BANKS == 2) ? search_line[4] : 1'b0][i] == search_line[26:4]) 
                search_hit = 1'b1; 
        end 
    end

    assign search_go = search_q && !search_hit && !pf_busy && (state == run);

    always_comb begin // use the bank of the corressponding addresss
        for (integer i = 0; i < 4; i++) begin
            data_dout[i] = data_dout_b[(BANKS == 2) ? pipeline_addr[9] : 1'b0][i];
            tag_dout[i]  = tag_dout_b[(BANKS == 2) ? pipeline_addr[9] : 1'b0][i];
        end
        valid_dout = valid_dout_b[(BANKS == 2) ? pipeline_addr[9] : 1'b0];
    end

    generate for (genvar b = 0; b < BANKS; b++) begin : banks //need a for loop for each bank
    for (genvar i = 0; i < 4; i++) begin : arrays //creates 4 arrays for the 4 way set associative
        mp_cache_data_array data_array (
            .clk0       (clk),
            .csb0       (data_csb[i] || (input_bank != 1'($unsigned(b)))),  //needed to avoid a synth warning
            .web0       (data_web[i]),
            .wmask0     (data_wmask[i]),
            .addr0      (input_index), //index chooses which of the 16 sets 
            .din0       (data_din[i]),
            .dout0      (data_dout_b[b][i]) //each bank
        );
        mp_cache_tag_array tag_array (
            .clk0       (clk),
            .csb0       (tag_csb[i] || (input_bank != 1'($unsigned(b)))), 
            .web0       (tag_web[i]),
            .addr0      (input_index),
            .din0       (tag_din[i]),
            .dout0      (tag_dout_b[b][i]) 
        );
        sp_ff_array valid_array (
            .clk0       (clk),
            .rst0       (rst),
            .csb0       (valid_csb[i] || (input_bank != 1'($unsigned(b)))), 
            .web0       (valid_web[i]),
            .addr0      (input_index),
            .din0       (valid_din[i]),
            .dout0      (valid_dout_b[b][i]) //
        );
    end
    end endgenerate
    generate if (BANKS == 1) begin : one_bank // ununused bank outputs
        assign data_dout_b[1] = '{default: '0};
        assign tag_dout_b[1]  = '{default: '0};
        assign valid_dout_b[1] = '0;
    end endgenerate

    // sp_ff_array #(
    //     .WIDTH      (3) //there are still 16 different lrus arrays
    // ) lru_array (
    //     .clk0       (clk),
    //     .rst0       (rst),
    //     .csb0       (lru_csb),
    //     .web0       (lru_web),
    //     .addr0      (index),
    //     .din0       (lru_new),
    //     .dout0      (lru_old)
    // );

endmodule