`timescale 1ns/1ps
module lift_system #(
    parameter integer TRAVEL_TICKS=2000, OPEN_TICKS=500,
    HOLD_TICKS=1500, CLOSE_TICKS=500
)(
    input logic clk,rst,tick,alarm,
    input logic [15:0] car_set,car_cancel,
    input logic [7:0] up_set,up_cancel,down_set,down_cancel,
    output wire [5:0] floors,
    output wire [3:0] directions,
    output wire [5:0] states,
    output wire [15:0] cars,ups,downs,
    output wire [15:0] car_served,up_served,down_served
);
    logic [15:0] assign_up,assign_down;
    logic tie, next_tie;
    integer f,d,chosen;
    logic [5:0] c0,c1; // maximum route 21 + eight stops * 3 = 45
    logic [7:0] known_up,known_down;
    // Directed-distance dispatch, based on Elevator_Dispatching's group LOOK rule.
    // No reassignment: each hall request keeps its owner until service/cancellation.
    function automatic logic [5:0] cost(input integer car,fl,hd);
        integer p,dir;
        begin
            p=int'(floors[car*3+:3]);dir=int'(directions[car*2+:2]);
            if (dir==0) cost=6'((p>fl)?p-fl:fl-p);
            else if (dir==1) begin
                if (hd==1 && fl>=p) cost=6'(fl-p);
                else if (hd==2) cost=6'((7-p)+(7-fl));
                else cost=6'((7-p)+7+fl);
            end else begin
                if (hd==2 && fl<=p) cost=6'(p-fl);
                else if (hd==1) cost=6'(p+fl);
                else cost=6'(p+7+(7-fl));
            end
            // Each hall input compares the same snapshot in parallel. Do not feed
            // one newly assigned call into another call's combinational cost.
            for (integer k=0;k<8;k=k+1)
                if (((cars[car*8+k] || car_set[car*8+k]) && !car_cancel[car*8+k]) ||
                    (ups[car*8+k] && !up_cancel[k]) ||
                    (downs[car*8+k] && !down_cancel[k])) cost=cost+6'd3;
        end
    endfunction
    always_comb begin
        assign_up=0;assign_down=0; next_tie=tie;
        known_up=(ups[7:0]|ups[15:8]) & ~up_cancel;
        known_down=(downs[7:0]|downs[15:8]) & ~down_cancel;
        c0=0;c1=0;chosen=0;
        if (!alarm) begin
            for (f=0;f<8;f=f+1) begin
                for (d=1;d<=2;d=d+1) begin
                    if ((d==1 && f<7 && up_set[f] && !up_cancel[f] && !known_up[f]) ||
                        (d==2 && f>0 && down_set[f] && !down_cancel[f] && !known_down[f])) begin
                        c0=cost(0,f,d);c1=cost(1,f,d);
                        chosen=(c0<c1)?0:((c1<c0)?1:int'(next_tie));
                        if (c0==c1) next_tie=~next_tie;
                        if (d==1) assign_up[chosen*8+f]=1;
                        else assign_down[chosen*8+f]=1;
                    end
                end
            end
        end
    end
    always_ff @(posedge clk) if (rst) tie<=0; else tie<=next_tie;
    for (genvar g=0;g<2;g=g+1) begin: car
        lift_car #(.TRAVEL_TICKS(TRAVEL_TICKS),.OPEN_TICKS(OPEN_TICKS),
            .HOLD_TICKS(HOLD_TICKS),.CLOSE_TICKS(CLOSE_TICKS)) u_car(
            .clk,.rst,.tick,.alarm,
            .car_set(car_set[g*8+:8]),.car_cancel(car_cancel[g*8+:8]),
            .up_set(assign_up[g*8+:8]),.up_cancel,
            .down_set(assign_down[g*8+:8]),.down_cancel,
            .floor(floors[g*3+:3]),.direction(directions[g*2+:2]),.state(states[g*3+:3]),
            .car_pending(cars[g*8+:8]),.up_pending(ups[g*8+:8]),.down_pending(downs[g*8+:8]),
            .car_served(car_served[g*8+:8]),.up_served(up_served[g*8+:8]),
            .down_served(down_served[g*8+:8]));
    end
endmodule
