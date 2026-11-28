`timescale 1ns/1ps
// Level buttons: debounce, short on release, one long-cancel event per hold.
// Inhibition discards the gesture and requires a clean release before rearming.
module button_bank #(
    parameter integer N=16, DEBOUNCE_TICKS=20, LONG_TICKS=3000
)(
    input logic clk,rst,tick,
    input logic [N-1:0] raw,inhibit,
    output logic [N-1:0] stable,
    output logic [N-1:0] short_event,long_event
);
    (* ASYNC_REG="TRUE" *) logic [N-1:0] meta,sync;
    logic [N-1:0] armed,long_done;
    integer debounce[N],held[N];
    always_ff @(posedge clk) begin
        if (rst) begin meta<=0;sync<=0;end
        else begin meta<=raw;sync<=meta;end
    end
    always_ff @(posedge clk) begin
        short_event<=0;long_event<=0;
        if (rst) begin
            stable<=0;armed<=0;long_done<=0;
            for (integer k=0;k<N;k=k+1) begin debounce[k]<=0;held[k]<=0;end
        end else begin
            for (integer k=0;k<N;k=k+1) begin
                if (inhibit[k]) begin armed[k]<=0;held[k]<=0;long_done[k]<=1;end
                if (tick) begin
                    if (sync[k]==stable[k]) debounce[k]<=0;
                    else if (debounce[k]>=DEBOUNCE_TICKS-1) begin
                        debounce[k]<=0;stable[k]<=sync[k];
                        if (sync[k]) begin
                            armed[k]<=!inhibit[k];held[k]<=0;long_done[k]<=inhibit[k];
                        end else begin
                            if (armed[k] && !long_done[k] && !inhibit[k]) begin
                                if (held[k]>=LONG_TICKS-1) long_event[k]<=1;
                                else short_event[k]<=1;
                            end
                            armed[k]<=0;held[k]<=0;long_done[k]<=0;
                        end
                    end else debounce[k]<=debounce[k]+1;
                    if (stable[k] && armed[k] && !long_done[k] && !inhibit[k] &&
                        !(sync[k]!=stable[k] && debounce[k]>=DEBOUNCE_TICKS-1)) begin
                        if (held[k]>=LONG_TICKS-1) begin long_event[k]<=1;long_done[k]<=1;end
                        else held[k]<=held[k]+1;
                    end
                end
            end
        end
    end
endmodule
