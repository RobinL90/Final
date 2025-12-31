#include <verilated.h>          // Verilator runtime
#include <GL/glut.h>
#include <thread>
#include <iostream>
#include <atomic>
#include <cmath>
#include <string>

#include "VDevelopmentBoard.h" // from Verilating "DevelopmentBoard.v"

using namespace std;

void wait_10ns() {
    for (volatile int i = 0; i < 100; ++i) {
    }
}

VDevelopmentBoard* display; // instantiation of the model

uint64_t main_time = 0; // current simulation time
double sc_time_stamp() { // called by $time in Verilog
    return main_time;
}

// to wait for the graphics thread to complete initialization
bool gl_setup_complete = false;

// 640X480 VGA sync parameters
const int LEFT_PORCH        = 48;
const int ACTIVE_WIDTH      = 640;
const int RIGHT_PORCH       = 16;
const int HORIZONTAL_SYNC   = 96;
const int TOTAL_WIDTH       = 800;

const int TOP_PORCH         = 33;
const int ACTIVE_HEIGHT     = 480;
const int BOTTOM_PORCH      = 10;
const int VERTICAL_SYNC     = 2;
const int TOTAL_HEIGHT      = 525;

// Active region offsets (must match Verilog timing)
const int H_ACTIVE_START = 144; // H_SYNC(96) + LEFT_PORCH(48)
const int V_ACTIVE_START = 35;  // V_SYNC(2) + TOP_PORCH(33)

// pixels are buffered here
float graphics_buffer[ACTIVE_WIDTH][ACTIVE_HEIGHT][3] = {};

// calculating each pixel's size in accordance to OpenGL system
// each axis in OpenGL is in the range [-1:1]
float pixel_w = 2.0f / ACTIVE_WIDTH * 0.8f;
float pixel_h = 2.0f / ACTIVE_HEIGHT * 0.8f;

bool restart_triggered = false;

// LED / key states (shared between simulation + render threads)
std::atomic<int> leds_state[5];
std::atomic<int> keys[5];

static void init_io_state() {
    for(int i = 0; i < 5; i++) {
        keys[i].store(1);
        leds_state[i].store(1);
    }
}

const int WINDOW_WIDTH = 800;
const int WINDOW_HEIGHT = 600;
const int VGA_DISPLAY_HEIGHT = 480;
const int LED_DISPLAY_HEIGHT = 100;

// draw filled circle
void drawCircle(float cx, float cy, float r, int num_segments) {
    glBegin(GL_TRIANGLE_FAN);
    for(int i = 0; i < num_segments; i++) {
        float theta = 2.0f * 3.1415926f * float(i) / float(num_segments);
        float x = r * cosf(theta);
        float y = r * sinf(theta);
        glVertex2f(x + cx, y + cy);
    }
    glEnd();
}

// gets called periodically to update screen
void render(void) {
    glClear(GL_COLOR_BUFFER_BIT);

    // VGA region background
    glColor3f(0.1f, 0.1f, 0.1f);
    glRectf(-1.0f, -1.0f, 1.0f, 1.0f);

    // VGA region title
    glColor3f(1.0f, 1.0f, 1.0f);
    glRasterPos2f(-0.9f, 0.9f);
    std::string vga_title = "VGA screen";
    for (char c : vga_title) {
        glutBitmapCharacter(GLUT_BITMAP_9_BY_15, c);
    }

    // convert pixels into OpenGL rectangles
    for(int i = 0; i < ACTIVE_WIDTH; i++){
        for(int j = 0; j < ACTIVE_HEIGHT; j++){
            glColor3f(graphics_buffer[i][j][0], graphics_buffer[i][j][1], graphics_buffer[i][j][2]);
            // Adjust VGA display position
            float x1 = (i * pixel_w - 0.8f) * 0.8f;
            float y1 = (-j * pixel_h + 0.6f) * 0.8f + 0.3f;
            float x2 = ((i+1) * pixel_w - 0.8f) * 0.8f;
            float y2 = (-(j+1) * pixel_h + 0.6f) * 0.8f + 0.3f;
            glRectf(x1, y1, x2, y2);
        }
    }

    // LED region background
    glColor3f(0.2f, 0.2f, 0.2f);
    glRectf(-1.0f, -1.0f, 1.0f, -0.8f);

    // LED region title
    glColor3f(1.0f, 1.0f, 1.0f);
    glRasterPos2f(-0.9f, -0.85f);
    std::string led_title = "LED";
    for (char c : led_title) {
        glutBitmapCharacter(GLUT_BITMAP_9_BY_15, c);
    }

    // Draw LEDs
    float led_spacing = 1.6f / 6.0f;
    float led_radius = 0.04f;

    for(int i = 0; i < 5; i++){
        float x_pos = -0.8f + (i+1) * led_spacing;
        float y_pos = -0.9f;

        // base
        glColor3f(0.3f, 0.3f, 0.3f);
        drawCircle(x_pos, y_pos, led_radius * 1.2f, 20);

        // LED state: 0 = on, 1 = off
        if(leds_state[i].load() == 0){
            glColor3f(1.0f, 0.0f, 0.0f);
        } else {
            glColor3f(0.1f, 0.0f, 0.0f);
        }
        drawCircle(x_pos, y_pos, led_radius, 20);

        // index
        glColor3f(1.0f, 1.0f, 1.0f);
        glRasterPos2f(x_pos - 0.01f, y_pos - 0.06f);
        glutBitmapCharacter(GLUT_BITMAP_9_BY_15, '1' + i);
    }

    glFlush();
}

// timer to periodically update the screen
void glutTimer(int t) {
    glutPostRedisplay(); // re-renders the screen
    glutTimerFunc(t, glutTimer, t);
}

// keyboard input (a/s/d/f/g)
void keyPressed(unsigned char key, int x, int y) {
    switch(key) {
        case 'a':
            keys[0].store(0);
            restart_triggered = true;
            break;
        case 's':
            keys[1].store(0);
            break;
        case 'd':
            keys[2].store(0);
            break;
        case 'f':
            keys[3].store(0);
            break;
        case 'g':
            keys[4].store(0);
            break;
    }
}
void keyReleased(unsigned char key, int x, int y) {
    switch(key) {
        case 'a':
            keys[0].store(1);
            break;
        case 's':
            keys[1].store(1);
            break;
        case 'd':
            keys[2].store(1);
            break;
        case 'f':
            keys[3].store(1);
            break;
        case 'g':
            keys[4].store(1);
            break;
    }
}

// initiate and handle graphics
void graphics_loop(int argc, char** argv) {
    glutInit(&argc, argv);
    glutInitDisplayMode(GLUT_SINGLE);
    glutInitWindowSize(WINDOW_WIDTH, WINDOW_HEIGHT);
    glutInitWindowPosition(100, 100);
    glutCreateWindow("VGA and LED Simulator");
    glutDisplayFunc(render);
    glutSetKeyRepeat(GLUT_KEY_REPEAT_OFF);
    glutKeyboardFunc(keyPressed);
    glutKeyboardUpFunc(keyReleased);

    gl_setup_complete = true;

    // re-render every 16ms, around 60Hz
    glutTimerFunc(16, glutTimer, 16);
    glutMainLoop();
}

// tracking VGA signals
int coord_x = 0;
int coord_y = 0;
bool pre_h_sync = 0;
bool pre_v_sync = 0;

void apply_input() {
    display->reset = keys[0].load();
    display->B2 = keys[1].load();
    display->B3 = keys[2].load();
    display->B4 = keys[3].load();
    display->B5 = keys[4].load();
}

void update_leds(){
    leds_state[0].store(display->led1);
    leds_state[1].store(display->led2);
    leds_state[2].store(display->led3);
    leds_state[3].store(display->led4);
    leds_state[4].store(display->led5);
}

void display_eval(){
    apply_input();
    display->eval();
    update_leds();
}

// simulate for a single clock
void tick() {
    wait_10ns();
    main_time++;
    display->clk = 1;
    display_eval();

    wait_10ns();
    main_time++;
    display->clk = 0;
    display_eval();
}

// globally reset the model
void reset_model() {
    // Active-low reset (drive via key array so tick() keeps it asserted)
    keys[0].store(0);
    keys[1].store(1);
    keys[2].store(1);
    keys[3].store(1);
    keys[4].store(1);

    display->clk = 0;
    display_eval();

    for(int i = 0; i < 10; i++) {
        tick();
    }
    keys[0].store(1);

    // clear graphics buffer
    for(int i = 0; i < ACTIVE_WIDTH; i++) {
        for(int j = 0; j < ACTIVE_HEIGHT; j++) {
            graphics_buffer[i][j][0] = 0.0f;
            graphics_buffer[i][j][1] = 0.0f;
            graphics_buffer[i][j][2] = 0.0f;
        }
    }

    coord_x = 0;
    coord_y = 0;
    pre_h_sync = 0;
    pre_v_sync = 0;

    restart_triggered = false;
}

// read VGA outputs and update graphics buffer
void sample_pixel() {
    coord_x = (coord_x + 1) % TOTAL_WIDTH;

    if(display->h_sync && !pre_h_sync){ // on positive edge of h_sync (active high)
        coord_x = 0;
        coord_y = (coord_y + 1) % TOTAL_HEIGHT;
    }

    if(display->v_sync && !pre_v_sync){ // on positive edge of v_sync (active high)
        coord_y = 0;
    }

    if(coord_x >= H_ACTIVE_START && coord_x < H_ACTIVE_START + ACTIVE_WIDTH &&
       coord_y >= V_ACTIVE_START && coord_y < V_ACTIVE_START + ACTIVE_HEIGHT){
        int x_index = coord_x - H_ACTIVE_START;
        int y_index = coord_y - V_ACTIVE_START;
        int rgb = display->rgb;
        graphics_buffer[x_index][y_index][0] = float((rgb & 0xF800) >> 11) / 31.0f;
        graphics_buffer[x_index][y_index][1] = float((rgb & 0x07E0) >> 5) / 63.0f;
        graphics_buffer[x_index][y_index][2] = float((rgb & 0x001F) ) / 31.0f;
    }

    pre_h_sync = display->h_sync;
    pre_v_sync = display->v_sync;
}

int main(int argc, char** argv) {
    init_io_state();

    // create a new thread for graphics handling
    std::thread gl_thread(graphics_loop, argc, argv);
    gl_thread.detach();

    // wait for graphics initialization to complete
    while(!gl_setup_complete) {}

    Verilated::commandArgs(argc, argv);

    // create the model
    display = new VDevelopmentBoard;

    // reset the model
    reset_model();

    // cycle accurate simulation loop
    while (!Verilated::gotFinish()) {
        if (restart_triggered) {
            reset_model();
        }

        tick();
        tick();
        // the clock frequency of VGA is half of that of the whole model,
        // so we sample from VGA every other clock
        sample_pixel();
    }

    display->final();
    delete display;
}
