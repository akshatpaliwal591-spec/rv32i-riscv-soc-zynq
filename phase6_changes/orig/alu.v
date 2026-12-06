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
                
                                        result = src1 << src2;
            
                6'b000100 : // set less than
                        begin
                            
                                        result = (src1 < src2) ? 1 : 0;
                            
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
                                result = src1 >> src2;
                         end
                   
                   6'b001000 : // shift right arthimetic
                        begin
                                result = src1 >>> src2;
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
               
                                result = imm_val_r << shamt; // shift left logical immediate

                    6'b100011 :
                                result = (imm_val_r < src1) ? 1 : 0;// SET LESS THAN IMMEDIATE
                                              
                                
                    6'b010000 :              
                               result = src1 >> imm_val_r; // shift right logical immediate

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
                                result = (src2 >= src1) ? 1 : 0 ; //bgeq (signed);
                   
                   6'b100110 : // branch less than unsigned
                                result = ($unsigned(src1) < $unsigned(src2)) ? 1 : 0;

                   6'b100111 : // branch greater/equal unsigned  
                                result = ($unsigned(src2) >= $unsigned(src1)) ? 1 : 0;

                   6'b100000 : //branch less than instruction (signed)
                                
                                result = (src1 < src2) ? 1 : 0 ;
            endcase
           end
 
endmodule
