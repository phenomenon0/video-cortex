#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-11-lead-strips-joining-stained-glass
// Iris window | cut opalescent glass held by raised lead flanges and soldered nodes.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
uniform float uTime;
uniform int uCamMode,uLightMode;
const vec2 root=vec2(.018,.20);
float seam=5.,joint=5.,key=0.;
vec3 tint;
vec2 uv;
void node(vec2 p,vec2 a){joint=min(joint,length(p-a));}
void cut(vec2 p,vec2 a,vec2 b,float width,vec3 dye,float id){
    vec2 d=b-a;float l=length(d);vec2 u=d/l;
    vec2 q=vec2(dot(p-a,u),dot(p-a,vec2(-u.y,u.x)));
    float r=(sq(.5*l)+sq(width))/(2.*width);
    float edge=length(vec2(q.x-.5*l,abs(q.y)+r-width))-r;
    if(edge<0.){tint=dye;key=id;seam=-edge;uv=q;}
    else seam=min(seam,max(edge,max(-q.x,q.x-l)));
}
// Curved background cuts through the tips of each pair of petals.
float course(vec2 p,vec2 a,vec2 b,float left,float right,float bow){
    vec2 lo=p.x<a.x?vec2(-.87,left):p.x<b.x?a:b;
    vec2 hi=p.x<a.x?a:p.x<b.x?b:vec2(.87,right);
    float t=sat((p.x-lo.x)/(hi.x-lo.x));
    float y=mix(lo.y,hi.y,t)+bow*t*(1.-t);
    float slope=(hi.y-lo.y+bow*(1.-2.*t))/(hi.x-lo.x);
    float h=(p.y-y)*inversesqrt(1.+slope*slope);
    if(p.x<a.x || p.x>b.x || a.y>.7 || (a.y<-.3 && p.x<-.088))
        seam=min(seam,abs(h));
    node(p,a);node(p,b);node(p,vec2(-.87,left));node(p,vec2(.87,right));
    return h;
}
void pattern(vec2 p){
    uv=p;float x=abs(p.x);
    if(x>.87){
        vec2 q=vec2(x-1.095,mod(p.y+.215,.43)-.215);
        float dia=abs(q.x)+.66*abs(q.y)-.112;
        seam=min(min(x-.87,abs(x-.94)),.215-abs(q.y));
        if(x>.94){
            seam=min(seam,min(abs(dia)*.834,min(abs(q.x),abs(q.y))));
            if(dia<0.)seam=abs(dia)*.834;
            tint=dia<0.?vec3(.025,.37,.38):vec3(.008,.084,.14);
            node(q,vec2(sign(q.x)*.112,0));node(q,vec2(0,sign(q.y)*.112/.66));
            node(q,vec2(0,sign(q.y)*.215));
        }else tint=vec3(.95,.346,.029);
        key=40.+floor((p.y+.215)/.43)+((dia<0.||x<.94)?0.:step(0.,q.x)*7.+step(0.,q.y)*11.);
        node(q,vec2(-.155,sign(q.y)*.215));node(q,vec2(-.225,sign(q.y)*.215));
        if(x<.9){
            node(p,vec2(sign(p.x)*.87,p.x<0.?.66:.598));node(p,vec2(sign(p.x)*.87,p.x<0.?.36:.28));
            node(p,vec2(sign(p.x)*.87,p.x<0.?.021:.075));node(p,vec2(sign(p.x)*.87,p.x<0.?-.53:-.426));
            node(p,vec2(sign(p.x)*.87,-.72+.086*sin(.87*6.)*sign(p.x)));
        }
        node(q,vec2(-.155,0));

        return;
    }
    vec2 a=vec2(-.18,.81),b=vec2(.273,.735),c=vec2(-.563,.515),d=vec2(.62,.437);
    vec2 e=vec2(-.49,-.177),f=vec2(.411,-.257);
    vec2 h=vec2(-.681,-.41),i=vec2(.676,-.274);
    float sky=course(p,a,b,.66,.598,.32);
    course(p,c,d,.36,.28,.15);
    course(p,e,f,.021,.075,-.06);
    course(p,h,i,-.53,-.426,-.073);
    if(sky>0.)seam=min(seam,min(abs(p.x-a.x),abs(p.x-b.x)));
    if(p.y<-.53)seam=min(seam,abs(p.y+.72-.086*sin(p.x*6.))*.94);
    key=step(0.,sky);
    tint=mix(vec3(.012,.24,.32),vec3(.46,.86,.65),smoothstep(-.68,.36,p.y));
    tint=mix(tint,vec3(1.,.72,.31),smoothstep(.34,.86,p.y));
    cut(p,vec2(-.235,-1.53),root,.067,vec3(.085,.265,.032),8.);
    cut(p,vec2(-.30,-1.27),h,.103,vec3(.028,.217,.088),2.);
    cut(p,vec2(-.28,-1.39),i,.133,vec3(.099,.38,.048),13.);
    cut(p,root,c,.136,vec3(.125,.046,.59),22.);
    cut(p,root,a,.148,vec3(.235,.097,.72),35.);
    cut(p,root,b,.157,vec3(.155,.049,.65),41.);
    cut(p,root,d,.149,vec3(.30,.074,.60),55.);
    cut(p,root,e,.172,vec3(.043,.019,.34),71.);
    cut(p,root,f,.186,vec3(.068,.025,.43),84.);
    cut(p,root,mix(root,f,.61),.052,vec3(1.,.32,.008),97.);
    cut(p,root,mix(root,e,.61),.052,vec3(1.,.43,.011),99.);
    if(key==71.||key==84.){
        seam=min(seam,abs(uv.y));

    }
    node(p,mix(root,e,.61));node(p,mix(root,f,.61));
    float bead=length(p-root)-.084;
    if(bead<0.){tint=vec3(1.,.245,.008);key=101.;seam=-bead;uv=p-root;}
    seam=min(seam,min(abs(bead),.87-x));
    node(vec2(x,p.y),vec2(.87,.43*(floor(p.y/.43)+.5)));
    node(vec2(x,p.y),vec2(.87,-.72+.086*sin(.87*6.)*sign(p.x)));
}
// Narkowicz ACES approximation
vec3 film(vec3 c){return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));}
float relief(vec2 p){
    seam=5.;joint=5.;
    pattern(p);
    float d=seam+.0013*(noiseAt(p*85.)-.5);
    return .005*sqrt(max(0.,1.-sq(d/.0124)))+.008*exp(-sq(joint/.015));
}
void main(){
    vec2 v=screen();
    float span=uCamMode==1?.735:1.85;
    vec2 p=v*span+(uCamMode==1?vec2(.098,.144):vec2(0));
    float px=span/min(uResolution.x,uResolution.y);
    pattern(p);
    float t=6.2831853*fract(uTime/3.);
    vec2 lamp=vec2(.76*sin(t-2.95),.29+.39*cos(t-2.95));
    vec2 q=rot(.33*sin(key))*uv+key;
    float swirl=fb(q*vec2(5.,11.));
    vec2 ribbon=vec2(3.*q.x,29.*q.y+5.*swirl);
    float opal=fb(ribbon);
    float curl=fb(ribbon*2.4+opal*3.);
    float ripple=noiseAt(q*23.+swirl*1.2)+.22*noiseAt(q*59.)+.06*noiseAt(q*146.);
    vec2 n=vec2(dFdx(ripple),dFdy(ripple))/px;
    n=clamp(n*.0031,-.22,.22);
    vec2 ray=p-lamp+n;
    float sun=exp(-dot(ray,ray)*3.4);
    float fire=exp(-sq((length(ray)-.41)*15.));
    float light=.32+1.46*sun+.02*fire+.25*smoothstep(-.8,.6,p.y);
    if(uLightMode==2)light*=.32;
    if(uLightMode==3)light*=1.73;
    float milk=smoothstep(.48,.85,opal*.67+curl*.33);
    vec3 dye=mix(tint*tint,tint*1.7,smoothstep(.18,.78,swirl*.48+opal*.32+curl*.2));
    dye+=milk*vec3(.22,.18,.17);
    if(key==71.||key==84.){
        float angle=atan(uv.y,uv.x);
        float stroke=abs(sin(angle*24.+2.*swirl+uv.x*4.));
        dye*=1.-.43*(1.-smoothstep(.08,.40,stroke))*smoothstep(.19,.50,1.-uv.x+.2*curl);
    }
    vec3 glass=dye*light*(.58+.68*ripple);
    // Entrained air drawn out along the roll, with opposed bright and dark rims.
    vec2 cell=floor(q*vec2(12.,20.));
    float seed=rnd(cell);
    vec2 bubble=fract(q*vec2(12.,20.))-.5-.47*(vec2(rnd(cell+13.),rnd(cell-8.))-.5);
    float rad=.016+.073*sq(rnd(cell+22.));
    float edge=length(bubble)-rad;
    float ring=exp(-sq(edge/(.017+12.*px)))*smoothstep(.81,.96,seed);
    glass=glass*(1.-.29*ring)+ring*vec3(.33,.32,.26)*sat(.4-6.*bubble.y);
    float dist=seam+.0013*(noiseAt(p*85.)-.5);
    float bead=joint+.0025*(noiseAt(p*90.)-.5);
    float rim=min(dist-.0118,bead-.019);
    glass*=.21+.79*smoothstep(-.002,.024,rim);
    vec2 glare=p+2.7*n-lamp;
    glass+=vec3(.95,.86,.68)*.18*exp(-sq(glare.x*6.)-sq(glare.y*2.))*smoothstep(.001,.019,rim);
    float grain=noiseAt(p*245.)-.5;
    vec2 slope=vec2(0);
    if(rim<px){
        vec2 dx=vec2(.0012,0);
        slope=vec2(relief(p+dx)-relief(p-dx),relief(p+dx.yx)-relief(p-dx.yx))/.0024;
        slope+=.072*vec2(grain,noiseAt(p*146.)-.5);
    }
    vec3 N=normalize(vec3(-slope,1));
    vec3 R=reflect(vec3(0,0,-1),N);
    vec3 L=normalize(vec3(lamp-p,uLightMode==2?.24:.86));
    float gleam=pow(sat(dot(L,R)),21.);
    float sky=smoothstep(.05,.74,R.y-.31*R.x);
    vec3 metal=vec3(.015,.018,.023)*(.61+.58*grain+.5*noiseAt(p*57.));
    metal+=vec3(.09,.104,.125)*sky+vec3(.34,.29,.21)*gleam;
    metal*=1.+.94*exp(-sq(bead/.021));
    metal*=1.-.73*smoothstep(-.003,0.,rim);
    if(uLightMode==3)metal*=.36;
    vec3 col=mix(metal,glass,smoothstep(-.64*px,.64*px,rim));
    col=film(col*(1.-.32*dot(v,v)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}
