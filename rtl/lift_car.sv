`timescale 1ns/1ps
// Eight-floor directional collective LOOK controller.
// Live per-floor request tables; a one-clock inbox isolates dispatch timing.
// Per-visit service flags prevent repeat arrivals at this floor blocking departure.
module lift_car #(
    parameter integer TRAVEL_TICKS=2000,
    parameter integer OPEN_TICKS=500,
    parameter integer HOLD_TICKS=1500,
    parameter integer CLOSE_TICKS=500
)(
    input logic clk, rst, tick, alarm,
    input logic [7:0] car_set, car_cancel, up_set, up_cancel, down_set, down_cancel,
    output logic [2:0] floor,
    output logic [1:0] direction, // 0 idle, 1 up, 2 down (service direction)
    output logic [2:0] state, // 0 choose, 1 move, 2 opening, 3 open, 4 closing
    output logic [7:0] car_pending, up_pending, down_pending,
    output logic [7:0] car_served, up_served, down_served
);
    logic [7:0] inbox_c, inbox_u, inbox_d, table_c, table_u, table_d; // inbox + live C/U/D tables
    logic [2:0] served_visit, next_visit; // C/U/D already served since last movement
    logic here_c, here_u, here_d;
    logic [7:0] next_inbox_c, next_inbox_u, next_inbox_d, next_c, next_u, next_d;
    logic [2:0] nf, ns;
    logic [1:0] dir;
    integer timer, nt, i, target;
    logic above, below, stop_here;
    logic [7:0] work;
    assign car_pending=inbox_c|table_c;
    assign up_pending=inbox_u|table_u;
    assign down_pending=inbox_d|table_d;

    // Fixed eight-floor distance ordering. Lower floor wins an equal distance.
    // A priority encoder avoids a serial chain of arithmetic minimum comparisons.
    function automatic logic [2:0] nearest(input logic [2:0] p,input logic [7:0] m);
        case(p)
            0:nearest=m[0]?3'd0:m[1]?3'd1:m[2]?3'd2:m[3]?3'd3:m[4]?3'd4:m[5]?3'd5:m[6]?3'd6:3'd7;
            1:nearest=m[1]?3'd1:m[0]?3'd0:m[2]?3'd2:m[3]?3'd3:m[4]?3'd4:m[5]?3'd5:m[6]?3'd6:3'd7;
            2:nearest=m[2]?3'd2:m[1]?3'd1:m[3]?3'd3:m[0]?3'd0:m[4]?3'd4:m[5]?3'd5:m[6]?3'd6:3'd7;
            3:nearest=m[3]?3'd3:m[2]?3'd2:m[4]?3'd4:m[1]?3'd1:m[5]?3'd5:m[0]?3'd0:m[6]?3'd6:3'd7;
            4:nearest=m[4]?3'd4:m[3]?3'd3:m[5]?3'd5:m[2]?3'd2:m[6]?3'd6:m[1]?3'd1:m[7]?3'd7:3'd0;
            5:nearest=m[5]?3'd5:m[4]?3'd4:m[6]?3'd6:m[3]?3'd3:m[7]?3'd7:m[2]?3'd2:m[1]?3'd1:3'd0;
            6:nearest=m[6]?3'd6:m[5]?3'd5:m[7]?3'd7:m[4]?3'd4:m[3]?3'd3:m[2]?3'd2:m[1]?3'd1:3'd0;
            7:nearest=m[7]?3'd7:m[6]?3'd6:m[5]?3'd5:m[4]?3'd4:m[3]?3'd3:m[2]?3'd2:m[1]?3'd1:3'd0;
        endcase
    endfunction

    always_comb begin
        next_inbox_c=inbox_c; next_inbox_u=inbox_u; next_inbox_d=inbox_d; next_c=table_c; next_u=table_u; next_d=table_d;
        nf=floor; ns=state; dir=direction; nt=timer;
        car_served=0; up_served=0; down_served=0;
        work=0; above=0; below=0; stop_here=0;
        target=0;next_visit=served_visit;here_c=0;here_u=0;here_d=0;
        if (!alarm) begin
            // Accept events into a one-clock inbox; merge it into the live tables
            // on every clock, including movement and door phases. Cancel wins.
            next_inbox_c=(car_set & ~(table_c|inbox_c)) & ~car_cancel;
            next_inbox_u=(up_set & ~(table_u|inbox_u)) & ~up_cancel & 8'h7f;
            next_inbox_d=(down_set & ~(table_d|inbox_d)) & ~down_cancel & 8'hfe;
            next_c=(table_c|inbox_c) & ~car_cancel;
            next_u=(table_u|inbox_u) & ~up_cancel & 8'h7f;
            next_d=(table_d|inbox_d) & ~down_cancel & 8'hfe;
            here_c=next_c[floor] && !served_visit[0];
            here_u=next_u[floor] && !served_visit[1];
            here_d=next_d[floor] && !served_visit[2];
            if (tick) begin
                case (state)
                    1: begin
                        // Finish this floor-to-floor segment even if its target was cancelled.
                        if (timer >= TRAVEL_TICKS-1) begin
                            if (direction==1 && floor<7) nf=floor+1'b1;
                            else if (direction==2 && floor>0) nf=floor-1'b1;
                            ns=0; nt=0;next_visit=0;
                        end else nt=timer+1;
                    end
                    2: if (timer>=OPEN_TICKS-1) begin ns=3;nt=0;end else nt=timer+1;
                    3: if (timer>=HOLD_TICKS-1) begin ns=4;nt=0;end else nt=timer+1;
                    4: if (timer>=CLOSE_TICKS-1) begin ns=0;nt=0;end else nt=timer+1;
                    default: begin
                        nt=0;
                        if ((next_inbox_c|next_inbox_u|next_inbox_d)!=0) begin
                            // An event at this exact decision edge is first registered;
                            // decide next tick so a just-arrived floor call is not missed.
                        end else if ((next_c|next_u|next_d)==0) begin
                            dir=0;next_visit=0;
                        end else begin
                            work=next_c|next_u|next_d;
                            for (i=0;i<8;i=i+1) begin
                                if (work[i] && i>int'(floor)) above=1;
                                if (work[i] && i<int'(floor)) below=1;
                            end
                            if (dir==0) begin
                                target=int'(nearest(floor,work));
                                if (target>int'(floor)) dir=1;
                                else if (target<int'(floor)) dir=2;
                                else if (here_u) dir=1;
                                else if (here_d) dir=2;
                                else if (above) dir=1;
                                else if (below) dir=2;
                            end
                            // At a turnaround, switch service direction before opening.
                            if (dir==1 && !above && !here_c && !here_u) dir=2;
                            else if (dir==2 && !below && !here_c && !here_d) dir=1;
                            stop_here=here_c || (dir==1 && here_u) || (dir==2 && here_d);
                            if (stop_here) begin
                                car_served[floor]=here_c;
                                if (here_c) begin next_c[floor]=0;next_visit[0]=1;end
                                if (dir==1 && here_u) begin up_served[floor]=1;next_u[floor]=0;next_visit[1]=1;end
                                if (dir==2 && here_d) begin down_served[floor]=1;next_d[floor]=0;next_visit[2]=1;end
                                ns=2;
                            end else if ((dir==1 && above) || (dir==2 && below)) ns=1;
                            else if (!above && !below) begin
                                // Only repeat requests at this landing remain. With no
                                // other waiting floor, permit a fresh service visit.
                                next_visit=0;dir=0;
                            end
                            // A pure car call at the current floor can open with idle direction.
                        end
                    end
                endcase
            end
        end
    end
    always_ff @(posedge clk) begin
        if (rst) begin
            inbox_c<=0;inbox_u<=0;inbox_d<=0;table_c<=0;table_u<=0;table_d<=0;
            floor<=0;direction<=0;state<=0;timer<=0;served_visit<=0;
        end else begin
            inbox_c<=next_inbox_c;inbox_u<=next_inbox_u;inbox_d<=next_inbox_d;table_c<=next_c;table_u<=next_u;table_d<=next_d;
            floor<=nf;direction<=dir;state<=ns;timer<=nt;served_visit<=next_visit;
        end
    end
endmodule
