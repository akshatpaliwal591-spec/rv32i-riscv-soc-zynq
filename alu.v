`timescale 1ns / 1ps



module alu(
            input [31 :0 ] src1,
            input [31: 0 ] src2,
            input [5:0] alu_control,
            input [31:0] imm_val_r,
            input [4:0] shamt, // shift amount
            output reg [31:0 ] result

    );
    
    
    always@(*)
        begin
        
        
            case(alu_control)
            
            
                6'b000001 ://addition 
                                begin
                
                                        result = src1 + src2;
                                end
                6'b000010 : //subraction
                
                                        result = src1 - src2;
                6'b000011 : //shift left logical
                
                                        result = src1 << src2[4:0];                       // Phase 6: use rs2[4:0] only
            
                6'b000100 : // set less than
                        begin
                            
                                        result = ($signed(src1) < $signed(src2)) ? 1 : 0;  // Phase 6: signed
                            
                        end
                        
                 6'b000101 : // set less than unsigned
                        begin
                            
                            result = ($unsigned(src1) < $unsigned(src2)) ? 1 : 0;
                        end
                        
                        
                 6'b000110 : // xor operation
                        begin
                            
                                result = src1 ^ src2;
                        end
                        
                  6'b000111 : //shift right logical
                        begin
                                result = src1 >> src2[4:0];                       // Phase 6: rs2[4:0]
                         end
                   
                   6'b001000 : // shift right arthimetic
                        begin
                                result = $signed(src1) >>> src2[4:0];             // Phase 6: arithmetic, rs2[4:0]
                         end
                         
                    6'b001001 : //or operation
                        begin
                                result = src1 | src2;
                        end
                        
                    6'b001010 : // and operation
                            
                         begin
                                result = (src1) & src2 ;
                          end
                          
              
            

                     6'b001011 :
                                result = src1 + imm_val_r; // add immediate

                     6'b001100 :
               
                                result = src1 << shamt;          // SLLI (Phase 6 fix: was imm << shamt)

                    6'b100011 :
                                result = ($signed(src1) < $signed(imm_val_r)) ? 1 : 0; // SLTI (Phase 6 fix: signed, operand order)
                                              
                                
                    6'b010000 :              
                               result = src1 >> imm_val_r[4:0]; // SRLI

                     6'b010010 :
                               result = $signed(src1) >>> shamt; // SRAI (Phase 6: new code)

                    6'b001111 :
                               result = src1 ^ imm_val_r; // xor immediate (XORI)
              
                    6'b100101 :
          
                              result = (src1 < imm_val_r) ? 1 : 0; // set less than immediate 

              
                    6'b100100 :               //set less than unsigned this should be checked
                              result = ($unsigned(src1) < $unsigned(imm_val_r)) ? 1 : 0;
               
            
                   
                    6'b001110 :
              
                               result = src1 & imm_val_r; // and immediate
                  
                                       
                    
           
                    6'b010001 :                   
                              result = src1 | imm_val_r; // or immediate
                              
                                         
                   
                               
                               
                    // BRANCH INSTRUCTIONS
                    
                    6'B011011 :
                                result  =  (src1 == src2) ? 1 : 0; // if the two registers consists
                                                                   // of same values then result will be 1
                                                                   //else result will be 0
                                                                   
                    6'b011100 :
                                result = (src1 != src2) ? 1 : 0; // if the two registers consists of 
                                                                 // different values then the result will be 0
                                                                 //else the result will be 1 
                                                                 
                                                                 
                   6'b011111 :
                                result = ($signed(src1) >= $signed(src2)) ? 1 : 0; // BGE (Phase 6 fix: signed, operand order)
                   
                   6'b100110 : // branch less than unsigned
                                result = ($unsigned(src1) < $unsigned(src2)) ? 1 : 0;

                   6'b100111 : // branch greater/equal unsigned  
                                result = ($unsigned(src1) >= $unsigned(src2)) ? 1 : 0; // BGEU (Phase 6 fix: operand order)

                   6'b100000 : //branch less than instruction (signed)
                                
                                result = ($signed(src1) < $signed(src2)) ? 1 : 0 ; // BLT (Phase 6 fix: signed)

                   default :
                                result = 32'b0;                  // Phase 6: no latch / X for unused codes
            endcase
           end
 
endmodule
