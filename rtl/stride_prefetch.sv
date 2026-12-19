module stride_prefetch #(
    parameter SIZE = 16,
    parameter IDX = $clog2(SIZE)
)
(
    input logic clk, 
    input logic rst, 
    input logic update_valid, // high when a load is coming in
    input logic [31:0] update_pc,  //the pc of the load
    input logic [31:0] update_addr, //the address the load comes from

    output logic prefetch_valid, //When the calculations determine a prefetch needs to be made
    output logic [31:0] prefetch_addr, //the address to be prefetched
    input logic prefetch_ready 
);

    //putting the table struct in here because its only for this module
    typedef struct packed {
        logic valid;
        logic [29-IDX:0] stored_tag;
        logic [31:0] last_addr;
        logic [12:0] stride;
        logic [1:0] confidence;
    } table_entry;

    table_entry table_ [SIZE];

    table_entry entry_q; // need pipelineded registers
    logic [IDX-1:0] index_q;             
    logic [29-IDX:0] tag_q;              
    logic [31:0] addr_q;                 
    logic valid_q;         
    logic [31:0] expected_q; // pipeline reg for stride expected calculation              
    always_ff @(posedge clk) begin       
        if (rst) begin
            valid_q <= 1'b0;       
        end else begin
            valid_q <= update_valid;   
            entry_q <= table_[update_pc[1 + IDX:2]]; 

            // just the last addr (32 bits) + a signed extended stride 
            expected_q <= table_[update_pc[1 + IDX:2]].last_addr + {{19{table_[update_pc[1 + IDX:2]].stride[12]}}, table_[update_pc[1 + IDX:2]].stride};
            index_q <= update_pc[1 + IDX:2]; 
            tag_q <= update_pc[31:2 + IDX];  
            addr_q <= update_addr;           
        end
    end  

    //used to index the table
    
    // the tag of the new load 
    

    // difference between loads
    logic [31:0] delta;
    assign delta = addr_q - entry_q.last_addr;

    //need to extend the stride to 32 bits but 13 is enough to capture most differences
    logic [31:0] stride_extended;
    assign stride_extended = {{19{entry_q.stride[12]}}, entry_q.stride};

    // Prefetch guess by using the new addr and prefetching a stride times 8 length in front
    logic [31:0] prefetch_target; 
    assign prefetch_target = addr_q  + (stride_extended << 3); //multiply by 8 because there are 8 words in a cache line

    // if the new load hits something already in the table meaning that we have "training data" on it
    logic hit; 
    assign hit = valid_q && entry_q.valid && (entry_q.stored_tag == tag_q);

    // if we have training data and the guess matches what we see
    logic match;
    assign match = hit && (addr_q == expected_q);

    // we have seen a pattern
    logic confident;
    assign confident = (entry_q.confidence[1]); //confident when confidence is great or equal to 2

    // indexed for cache lines
    logic [26:0] current_line, new_line;
    assign current_line = addr_q[31:5]; //current cache line being accessed
    assign new_line = prefetch_target[31:5]; //predicted cache line 

    logic full;
    logic empty;
    logic duplicate;

    // to send to the fifo to be prefetched we need to have a confident match and for the fifo to not be full or contain a duplicate prediction
    logic send_to_fifo; 
    assign send_to_fifo = valid_q && match && confident && (new_line != current_line) && !full && !duplicate; 

    // if the delta fits in 13 bits signed
    logic delta_fits_in_stride; //check if delta can be concatenated into stride
    assign delta_fits_in_stride = (delta[31:12] == '0 || delta[31:12] == '1);

    always_ff @(posedge clk) begin

        if (rst) begin
            table_ <= '{default: '0}; // zero the whole table
        end else if (valid_q) begin
            if (!hit) begin //miss
                table_[index_q].valid <= 1'b1;
                table_[index_q].stored_tag <= tag_q;
                table_[index_q].last_addr <= addr_q;
                table_[index_q].stride <= 13'b0;
                table_[index_q].confidence <= 2'b0;
            end else if (match) begin //hit and match (become more confident)
                table_[index_q].confidence <= (entry_q.confidence != 2'b11) ? entry_q.confidence + 2'b1 : entry_q.confidence;
                table_[index_q].last_addr <= addr_q;
            end else begin //hit but not a match so we become less confident
                table_[index_q].last_addr <= addr_q;
                if (entry_q.confidence == 2'b00) begin
                    table_[index_q].stride <= (delta_fits_in_stride) ? delta[12:0] : 13'b0;
                end else begin
                    table_[index_q].confidence <= entry_q.confidence - 2'b1;
                end
            end
        end

    end  

    // fifo for the prefetcher specifically

    logic [26:0] prefetch_line [4]; 
    logic [3:0] valid_bits; 
    logic [1:0] head_ptr; //read pointer
    logic [1:0] tail_ptr; //write pointer

    assign full = valid_bits[tail_ptr];
    assign empty = !valid_bits[head_ptr]; 
   
    
    // since each entry has a valid bit we can use that to check full and empty


    always_comb begin
        duplicate = 1'b0;
        for (integer i = 0; i < 4; i++) begin
            if (valid_bits[i] && (prefetch_line[i] == new_line)) begin
                duplicate = 1'b1;
            end
        end
    end

    assign prefetch_valid = !empty;
    assign prefetch_addr = {prefetch_line[head_ptr], 5'b0};

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_bits <= '0;
            head_ptr <= '0;
            tail_ptr <= '0;
        end else begin
            if (send_to_fifo) begin //writing
                prefetch_line[tail_ptr] <= new_line;
                valid_bits[tail_ptr] <= 1'b1;
                tail_ptr <= tail_ptr + 1'b1;
            end
            if (prefetch_valid && prefetch_ready) begin //reading
                valid_bits[head_ptr] <= 1'b0;
                head_ptr <= head_ptr + 1'b1;
            end
        end
    end
endmodule