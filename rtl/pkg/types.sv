// Tip: consider copying  mp_verif/rtl/cpu/types.sv over here
package rv32im_types;

    localparam num_arch_reg = 32; //WILL NEVER CHANGE
    localparam num_phys_reg = 64; //Could increase this later
    localparam rob_size = 32; 
    localparam free_list_size = num_phys_reg - num_arch_reg;
    localparam lsq_size = 8;




    localparam arch_reg_index = $clog2(num_arch_reg); //log base 2 for the number of regs 
    localparam phys_reg_index = $clog2(num_phys_reg);
    localparam rob_index = $clog2(rob_size);
    localparam lsq_index = $clog2(lsq_size);

    localparam ras_size = 8;
    typedef logic [$clog2(ras_size) - 1:0] ras_ptr_t;

    typedef logic [arch_reg_index - 1:0] arch_reg_index_t; //only need to adjust one number moving forware
    typedef logic [phys_reg_index - 1:0] phys_reg_index_t;
    typedef logic [rob_index - 1:0] rob_index_t;
    typedef logic [lsq_index - 1:0] lsq_index_t;

    typedef enum logic [2:0] { //renamed these to prevent naming conflict in same package
        ALU_T, 
        MUL_DIV_T,
        LOAD_T, 
        STORE_T, 
        BRANCH_T, 
        JAL_T, 
        JALR_T
    } instruction_type_t;

    typedef struct packed {
        phys_reg_index_t phys_reg; //this is only the index of the phy reg
    } rat_entry_t;

    typedef struct packed {//this is the actual physical register struct
        logic [31:0] data;
        logic ready;
    } phys_reg_entry_t;

    typedef struct packed {
        logic        valid;
        logic        unconditional;
        logic [23:0] tag;
        logic [31:0] target;
    } btb_entry_t;

    typedef struct packed {
        logic               valid;
        logic               writes_rd;

        phys_reg_index_t     phys_reg;
        rob_index_t         rob_idx;
        logic [31:0]        data; 
        logic        is_branch;
        logic        actual_taken;
        logic [31:0] actual_next_pc;
    } common_data_bus_t;
    
    typedef struct packed {
        instruction_type_t  instr_type;
        logic               writes_rd;
        arch_reg_index_t    arch_rd;
        phys_reg_index_t    phys_rd;
        phys_reg_index_t   old_phys_rd; //used in commit 
        logic [31:0]        pc;
        logic [31:0]        instr;
        arch_reg_index_t arch_rs1;
        arch_reg_index_t arch_rs2;
        logic [31:0] predicted_next_pc;
        logic [9:0]  pht_index;
        ras_ptr_t ras_ptr;
    } rob_dispatch_information_t;
    
    typedef struct packed {
        logic   valid;
        logic   done; //0 means no 1 means yes

        rob_dispatch_information_t dispatch_info;
          
        logic           branch_pred;
        logic [31:0]    branch_target;
        logic           mispredict;
        logic        actual_taken;
        logic [31:0] actual_next_pc;    

        logic [31:0] mem_addr;
        logic [3:0] mem_rmask;
        logic [3:0] mem_wmask;
        logic [31:0] mem_rdata;
        logic [31:0] mem_wdata;

        // purely for spike

        logic [31:0] rs1_value;
        logic [31:0] rs2_value;
        logic [31:0] rd_value;   

    } rob_entry_t;

    typedef enum logic [5:0]{
        INVALID,
        ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND,
        ADDI, SLLI, SLTI, SLTIU, XORI, SRLI, SRAI, ORI, ANDI,
        LUI, AUIPC,
        MUL, MULH, MULHSU, MULHU,
        DIV, DIVU, REM, REMU,
        JAL, JALR,
        BEQ, BNE, BLT, BGE, BLTU, BGEU,
        LB, LH, LW, LBU, LHU,
        SB, SH, SW
    } decode_opcode_t;

    typedef struct packed {
        logic   valid;
        logic   addr_ready;

        decode_opcode_t opcode;
        rob_index_t rob_idx;
        phys_reg_index_t prd;
        logic writes_rd;

        logic [31:0] addr;
        logic [31:0] store_data;
        logic [3:0] byte_mask;
    } lsq_entry_t;

    typedef struct packed {
        logic           valid;
        decode_opcode_t opcode;
        phys_reg_index_t prd;
        rob_index_t     rob_idx;
        logic           writes_rd;
    } mult_stage_t;

    typedef struct packed {
        decode_opcode_t opcode;
        phys_reg_index_t prd;
        rob_index_t     rob_idx;
        logic           writes_rd;

        logic divide_by_0;
        logic [31:0] dividend;
    } div_stage_t;


    typedef enum logic [6:0] {
        op_b_lui       = 7'b0110111, // load upper immediate (U type)
        op_b_auipc     = 7'b0010111, // add upper immediate PC (U type)
        op_b_jal       = 7'b1101111, // jump and link (J type)
        op_b_jalr      = 7'b1100111, // jump and link register (I type)
        op_b_br        = 7'b1100011, // branch (B type)
        op_b_load      = 7'b0000011, // load (I type)
        op_b_store     = 7'b0100011, // store (S type)
        op_b_imm       = 7'b0010011, // arith ops with register/immediate operands (I type)
        op_b_reg       = 7'b0110011  // arith ops with register operands (R type)
    } rv32i_opcode;

    typedef enum logic [2:0] {
        arith_f3_add   = 3'b000, // check logic 30 for sub if op_reg op
        arith_f3_sll   = 3'b001,
        arith_f3_slt   = 3'b010,
        arith_f3_sltu  = 3'b011,
        arith_f3_xor   = 3'b100,
        arith_f3_sr    = 3'b101, // check logic 30 for logical/arithmetic
        arith_f3_or    = 3'b110,
        arith_f3_and   = 3'b111
    } arith_f3_t;

    typedef enum logic [2:0] {
        load_f3_lb     = 3'b000,
        load_f3_lh     = 3'b001,
        load_f3_lw     = 3'b010,
        load_f3_lbu    = 3'b100,
        load_f3_lhu    = 3'b101
    } load_f3_t;

    typedef enum logic [2:0] {
        store_f3_sb    = 3'b000,
        store_f3_sh    = 3'b001,
        store_f3_sw    = 3'b010
    } store_f3_t;

    typedef enum logic [2:0] {
        branch_f3_beq  = 3'b000,
        branch_f3_bne  = 3'b001,
        branch_f3_blt  = 3'b100,
        branch_f3_bge  = 3'b101,
        branch_f3_bltu = 3'b110,
        branch_f3_bgeu = 3'b111
    } branch_f3_t;

    typedef enum logic [2:0]{
        mult_f3_mul = 3'b000,
        mult_f3_mulh = 3'b001,
        mult_f3_mulhsu = 3'b010,
        mult_f3_mulhu = 3'b011,
        mult_f3_div = 3'b100,
        mult_f3_divu = 3'b101,
        mult_f3_rem = 3'b110,
        mult_f3_remu = 3'b111
    } mult_f3_t;

    // instructions that have the funct7 field.
    typedef enum logic [6:0] {
        base           = 7'b0000000,
        variant        = 7'b0100000,
        mult           = 7'b0000001
    } funct7_t;

    typedef enum logic [2:0] {
        alu_op_add     = 3'b000,
        alu_op_sll     = 3'b001,
        alu_op_sra     = 3'b010,
        alu_op_sub     = 3'b011,
        alu_op_xor     = 3'b100,
        alu_op_srl     = 3'b101,
        alu_op_or      = 3'b110,
        alu_op_and     = 3'b111
    } alu_ops;

    typedef union packed {
        logic [31:0] word;

        struct packed {
            logic [11:0] i_imm;
            logic [4:0]  rs1;
            logic [2:0]  funct3;
            logic [4:0]  rd;
            rv32i_opcode opcode;
        } i_type;

        struct packed {
            logic [6:0]  funct7;
            logic [4:0]  rs2;
            logic [4:0]  rs1;
            logic [2:0]  funct3;
            logic [4:0]  rd;
            rv32i_opcode opcode;
        } r_type;

        struct packed {
            logic [11:5] imm_s_top;
            logic [4:0]  rs2;
            logic [4:0]  rs1;
            logic [2:0]  funct3;
            logic [4:0]  imm_s_bot;
            rv32i_opcode opcode;
        } s_type;

        struct packed {
            logic [11:5] imm_b_top;
            logic [4:0]  rs2;
            logic [4:0]  rs1;
            logic [2:0]  funct3;
            logic [4:0]  imm_b_bot;
            rv32i_opcode opcode;
        } b_type;

        struct packed {
            logic [31:12] imm;
            logic [4:0]   rd;
            rv32i_opcode  opcode;
        } u_type;

        struct packed {
            logic [31:12] imm;
            logic [4:0]   rd;
            rv32i_opcode  opcode;
        } j_type;

    } instr_t;

   

    typedef struct packed {
        logic [31:0]    pc;
        logic [31:0]    instr;
        instruction_type_t instr_type;
        logic [9:0]  pht_index;
        logic [31:0] predicted_next_pc;

        decode_opcode_t opcode;

        logic [4:0]     rs1_s;
        logic [4:0]     rs2_s;
        logic           rs1_used;
        logic           rs2_used;
        logic [4:0]     rd_s;

        logic [31:0]    imm;

        logic           regf_we;
        ras_ptr_t ras_ptr;
    } decode_reg_t;

    typedef struct packed {
        decode_opcode_t  opcode;

        logic [31:0]     pc;
        logic [31:0]     instr;
        instruction_type_t instr_type;
        logic [31:0]     imm;

        logic            rs1_used;
        logic            rs2_used;

        phys_reg_index_t prs1;
        phys_reg_index_t prs2;
        phys_reg_index_t prd;

        logic prs1_ready;
        logic prs2_ready;

        // logic [31:0]     src1_data;
        // logic [31:0]     src2_data;

        // logic            src1_ready;
        // logic            src2_ready;

        logic            writes_rd;
        rob_index_t      rob_idx;
        lsq_index_t      lsq_idx;

    } renamed_inst_t; 
endpackage