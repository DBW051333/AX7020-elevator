`timescale 1ns/1ps
module keypad_scan #(
    parameter integer SLOT_CYCLES=12500 // 250us, full frame 1ms at 50MHz
)(
    input logic clk,rst,
    input logic [3:0] cols_n, // KEY0..3 (KEY3 is the K1 column)
    output logic [1:0] row_index,
    output logic [15:0] keys, // bit0=K1 ... bit15=K16
    output logic ghost
);
    (* ASYNC_REG="TRUE" *) logic [3:0] meta,sync;
    logic [15:0] frame,complete;
    logic [3:0] common;
    logic ambiguous;
    integer counter;
    always_comb begin
        complete=frame;
        for (integer c=0;c<4;c=c+1) complete[int'(row_index)*4+c]=~sync[3-c];
        ambiguous=0;common=0;
        for (integer a=0;a<4;a=a+1)
            for (integer b=a+1;b<4;b=b+1) begin
                common=complete[a*4+:4]&complete[b*4+:4];
                if ((common & (common-1'b1))!=0) ambiguous=1;
            end
    end
    always_ff @(posedge clk) begin
        if (rst) begin meta<=4'hf;sync<=4'hf;frame<=0;keys<=0;ghost<=0;row_index<=0;counter<=0;end
        else begin
            meta<=cols_n;sync<=meta;
            if (counter>=SLOT_CYCLES-1) begin
                counter<=0;frame<=complete;row_index<=row_index+1'b1;
                if (row_index==3) begin
                    if (ambiguous) begin keys<=0;ghost<=1;end
                    else if (ghost) begin
                        keys<=0;
                        if (complete==0) ghost<=0;
                    end else keys<=complete;
                end
            end else counter<=counter+1;
        end
    end
endmodule
