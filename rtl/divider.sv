module divider 
import rv32im_types::*;
#(
    parameter A_width = 33,
    parameter B_width = 33
) (
    input  logic        clk,
    input  logic        rst,
    input logic flush,
    input  logic        in_valid,
    output logic        in_ready,
    input  logic        out_ready,

    input  renamed_inst_t inst_in,
    input  logic [31:0] rs1_v,
    input  logic [31:0] rs2_v,

    
    output common_data_bus_t cdb_out  
);

logic [32:0] a, b;
logic [32:0] quotient, remainder;
logic start;
logic complete;
logic divide_by_0;
logic [31:0] div_result;

typedef enum logic [1:0] {
    IDLE, //wait for input to be valid and ready
    RUN, //lets the IP running calculations until complete asserted
    FINISH //wait in stage until writeback is accepted
} state_t;

state_t state, next_state;
div_stage_t stage_0;

DW_div_seq #(
    .a_width     (33),
    .b_width     (33),
    .tc_mode     (1),
    .num_cyc     (11), //we should probably play around with this
    .rst_mode    (1),
    .input_mode  (1),
    .output_mode (1),
    .early_start (0)
) U1     (
    .clk         (clk),
    .rst_n       (!(rst|| flush)),
    .hold        (1'b0),
    .start       (start),
    .a           (a),
    .b           (b),
    .complete    (complete),
    .divide_by_0 (divide_by_0),
    .quotient    (quotient),
    .remainder   (remainder)
);

logic complete_prev_div;
logic complete_rise; //edge detection for complete 

assign complete_rise = !complete_prev_div && complete; 

assign in_ready = (state == IDLE) && !flush;
assign start = in_ready && in_valid;

always_comb begin
    cdb_out = '0;
    cdb_out.valid = (state == FINISH);
    cdb_out.phys_reg = stage_0.prd;
    cdb_out.rob_idx = stage_0.rob_idx;
    cdb_out.writes_rd = stage_0.writes_rd;
    cdb_out.data = div_result;

    a = {1'b0, rs1_v};
    b = {1'b0, rs2_v};
    
    //decide the sign of inputs depending on instruction
    unique case (inst_in.opcode)
        DIV: begin 
            a = {rs1_v[31], rs1_v};
            b = {rs2_v[31], rs2_v};
        end
        DIVU: begin 
            a = {1'b0, rs1_v};
            b = {1'b0, rs2_v};
        end
        REM: begin 
            a = {rs1_v[31], rs1_v};
            b = {rs2_v[31], rs2_v};
        end
        REMU: begin 
            a = {1'b0, rs1_v};
            b = {1'b0, rs2_v};
        end
        default: ;
    endcase
end

always_comb begin
    next_state = state;

    unique case (state) 
        IDLE: begin
            if (start) begin
                next_state = RUN;
            end
            else begin
                next_state = IDLE;
            end
        end
        RUN: begin
            if (complete_rise) begin
                next_state = FINISH;
            end
            else begin
                next_state = RUN;
            end
        end
        FINISH: begin
            if (out_ready) begin
                next_state = IDLE;
            end
        end
        default: next_state = IDLE;
    endcase
end

always_ff @(posedge clk) begin
    if (rst || flush) begin
        state <= IDLE;
        stage_0 <= '0;
        div_result <= '0;
        complete_prev_div <= 1'b1; //prevents a rise from happening during reset 

    end
    else begin
        state <= next_state;
        complete_prev_div <= complete;

        if (start) begin
            stage_0.opcode <= inst_in.opcode;
            stage_0.prd <= inst_in.prd;
            stage_0.rob_idx <= inst_in.rob_idx;
            stage_0.writes_rd <= inst_in.writes_rd;
            stage_0.divide_by_0 <= (rs2_v == 32'b0);
            stage_0.dividend <= rs1_v;
        end
        if (state == RUN && complete_rise) begin
            //decide outputs
            unique case (stage_0.opcode)
                //quotient must be -1 if divided by 0
                DIV: begin
                    div_result <= stage_0.divide_by_0 ? 32'hFFFFFFFF : quotient[31:0];
                end
                DIVU: begin
                    div_result <= stage_0.divide_by_0 ? 32'hFFFFFFFF : quotient[31:0];
                end
                //remainder stays as dividend if divided by 0
                REM: begin
                    div_result <= stage_0.divide_by_0 ? stage_0.dividend : remainder[31:0];
                end
                REMU: begin
                    div_result <= stage_0.divide_by_0 ? stage_0.dividend : remainder[31:0];
                end
                default: div_result <= '0;
            endcase
        end
    end
end

endmodule